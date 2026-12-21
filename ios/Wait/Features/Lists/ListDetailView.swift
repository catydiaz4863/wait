import SwiftUI

/// One list: add at the top, tap the circle to check off, tap a thing to edit it.
/// Shopping lists can have stores: at any of them (if it's in My places) the whole
/// list comes up. Items themselves don't belong to a store.
struct ListDetailView: View {
    let listId: String

    @Environment(ItemStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @FocusState private var adding: Bool
    @State private var newText = ""
    @State private var editing: ListEntry?
    @State private var renaming = false
    @State private var newName = ""
    @State private var confirmsDelete = false
    @State private var showsDone = false
    @State private var discovering = false
    @State private var search = PlaceSearch.shared
    @State private var editingStores = false
    @State private var sharing = false
    /// Tap a long name to see all of it (48.16).
    @State private var showsFullName = false
    // Search and filters inside the list (48.5).
    @State private var query = ""
    @State private var show: ListItems.Show = .all
    @State private var pickedTags: Set<String> = []
    @State private var order: ListItems.Order = .usual
    /// "How was it?" (48.6).
    @State private var finishing: ListEntry?
    @State private var editingAddOns = false
    @State private var friendsList = Friends.shared
    @State private var account = Account.shared
    /// "Told Angel 🛒" after Heading to the store.
    @State private var headingNote: String?
    @State private var heading = false

    private var me: String { ListItems.myKey(account: account.accountId) }
    @AppStorage(LocationLevel.storageKey) private var locationLevel = LocationLevel.search.rawValue

    var body: some View {
        if let list = store.lists.first(where: { $0.id == listId }) {
            content(list)
        } else {
            Text("This list is gone.")
                .foregroundStyle(Theme.secondaryText)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Theme.background)
        }
    }

    private func content(_ list: ItemList) -> some View {
        let all = store.entries(in: list)
        let features = list.features
        let shown = ListItems.filtered(all, query: query, show: show, tags: pickedTags, order: order,
                                       scales: features.ratings)
        let open = shown.filter { !$0.isDone }
        let done = shown.filter(\.isDone)
        let groups = Self.groups(open, byStore: false)
        let filtering = !query.isEmpty || show != .all || !pickedTags.isEmpty
        let share = store.share(for: list.id)
        // Can see only, and not mine (48.11): look and claim, nothing else.
        let looksOnly = share?.looksOnly == true

        return List {
            Section {
                if !looksOnly {
                HStack(spacing: 12) {
                    Image(systemName: "plus.circle.fill")
                        .font(.title3)
                        .foregroundStyle(Theme.primary)
                    TextField(placeholder(list), text: $newText)
                        .focused($adding)
                        .submitLabel(.done)
                        .onSubmit { add(to: list) }
                }
                .listRowBackground(Theme.surface)
                .onChange(of: newText) { _, text in
                    guard list.kind == .places, locationLevel != LocationLevel.off.rawValue, adding else {
                        return search.clear()
                    }
                    search.search(text)
                }
                // Places lists: real places as I type; tapping one adds it with its address.
                if list.kind == .places, !newText.isEmpty {
                    PlaceSuggestionRows { place in
                        add(place, to: list)
                    }
                    .listRowBackground(Theme.surface)
                }
                }
            } header: {
                VStack(alignment: .leading, spacing: 6) {
                    titleHeader(list)
                    if let share, share.isGoing, !share.others.isEmpty {
                        sharedLine(share)
                    }
                    if list.kind == .shopping {
                        storesLine(list)
                    }
                }
                .textCase(nil)
            }

            if list.needsTypeCheck, !looksOnly {
                Section {
                    typeCheck(list, count: all.count)
                }
            }

            // Groceries with others (48.4): tell them, so they can add things. Never where.
            if let share, share.isGoing, !share.others.isEmpty, list.kind == .shopping, !looksOnly {
                Section {
                    Button {
                        tellHeading(share)
                    } label: {
                        Label(heading ? "Telling them…" : "Heading to the store", systemImage: "cart")
                            .font(.body.weight(.bold))
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(heading)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                } footer: {
                    Text(headingNote ?? "Tells \(Self.names(share.others.filter(\.isGoing).map(\.displayName))) you're going, so they can add things. It never shares where you are.")
                }
            }

            if Self.showsFilters(list, count: all.count) {
                Section {
                    filters(list, all: all)
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets(top: 2, leading: 0, bottom: 2, trailing: 0))
                }
            }

            if filtering && open.isEmpty && done.isEmpty {
                Section {
                    Text("Nothing matches. Try another word or chip.")
                        .font(.subheadline)
                        .foregroundStyle(Theme.secondaryText)
                        .listRowBackground(Color.clear)
                }
            } else if open.isEmpty && done.isEmpty {
                Section {
                    Text(looksOnly ? "Nothing here yet." : "Nothing here yet. Add above, or tell wait. in the chat.")
                        .font(.subheadline)
                        .foregroundStyle(Theme.secondaryText)
                        .listRowBackground(Color.clear)
                }
            }

            ForEach(groups) { group in
                Section {
                    ForEach(group.entries) { entry in
                        row(entry, showsStore: list.kind != .shopping)
                    }
                } header: {
                    if let title = group.title {
                        Text(title)
                    } else if list.keepsDone, !open.isEmpty {
                        Text("Want to · \(open.count)")
                    }
                }
            }

            // Keep when done: what I did stays, in plain sight (48.5).
            if list.keepsDone, !done.isEmpty {
                Section {
                    ForEach(done) { entry in
                        row(entry, showsStore: list.kind != .shopping)
                    }
                } header: {
                    Text("Done · \(done.count)")
                }
            } else if !done.isEmpty {
                Section {
                    DisclosureGroup(isExpanded: $showsDone) {
                        ForEach(done) { entry in
                            row(entry, showsStore: list.kind != .shopping)
                        }
                        Button(list.kind == .places ? "Clear (keeps the ones you loved)" : "Clear checked-off",
                               role: .destructive) {
                            store.clearDone(in: list)
                            Haptics.light()
                        }
                    } label: {
                        Text(list.kind == .places
                             ? "Been · \(done.count)"
                             : (done.count == 1 ? "1 checked off" : "\(done.count) checked off"))
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Theme.secondaryText)
                    }
                    .listRowBackground(Theme.surface)
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        // So tapping wait. here knows "eggs" go on this list.
        .onAppear {
            AppRouter.shared.openList = .init(id: list.id, name: list.name)
            ListUse.record(list.id)
        }
        .onDisappear {
            if AppRouter.shared.openList?.id == list.id { AppRouter.shared.openList = nil }
        }
        // The name is the header above, so a long one wraps instead of being cut off.
        .navigationTitle(list.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                Text("")
            }
        }
        .toolbar {
            if list.kind == .places, locationLevel != LocationLevel.off.rawValue {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        discovering = true
                    } label: {
                        Image(systemName: "location.magnifyingglass")
                    }
                    .accessibilityLabel("Find new places nearby")
                }
            }
            if Friends.shared.isAvailable {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        sharing = true
                    } label: {
                        Image(systemName: store.isShared(list.id) ? "person.2.fill" : "person.badge.plus")
                    }
                    .accessibilityLabel(store.isShared(list.id) ? "Shared with friends" : "Share with a friend")
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    // Can see only (48.11): pin it for me, nothing that changes it for everyone.
                    let looksOnly = store.share(for: list.id)?.looksOnly == true
                    if !looksOnly {
                    Button {
                        newName = list.name
                        renaming = true
                    } label: {
                        Label("Rename", systemImage: "pencil")
                    }
                    Button {
                        editingAddOns = true
                    } label: {
                        Label("Add-ons", systemImage: "slider.horizontal.3")
                    }
                    }
                    Button {
                        store.setPinned(list, list.pinnedAt == nil)
                    } label: {
                        Label(list.pinnedAt == nil ? "Pin to the top" : "Unpin",
                              systemImage: list.pinnedAt == nil ? "pin" : "pin.slash")
                    }
                    if !looksOnly {
                    Menu {
                        ForEach(ItemList.Style.allCases, id: \.self) { style in
                            Button {
                                store.setStyle(style, of: list)
                                Haptics.tap()
                            } label: {
                                if list.type == style && !list.needsTypeCheck {
                                    Label("\(style.emoji) \(style.title)", systemImage: "checkmark")
                                } else {
                                    Text("\(style.emoji) \(style.title)")
                                }
                            }
                        }
                    } label: {
                        Label("Change type", systemImage: "arrow.triangle.2.circlepath")
                    }
                    Button(role: .destructive) {
                        confirmsDelete = true
                    } label: {
                        Label("Delete list", systemImage: "trash")
                    }
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .confirmationDialog("Delete \(list.name) and everything on it?", isPresented: $confirmsDelete, titleVisibility: .visible) {
                    Button("Delete list", role: .destructive) {
                        store.delete(list)
                        ListUse.forget(list.id)
                        dismiss()
                    }
                } message: {
                    if store.isShared(list.id) {
                        Text("It's shared: this deletes it for everyone on it.")
                    }
                }
            }
        }
        .alert("Rename list", isPresented: $renaming) {
            TextField("Name", text: $newName)
            Button("Save") {
                let name = newName.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !name.isEmpty else { return }
                var renamed = list
                renamed.name = name
                store.update(renamed)
            }
            Button("Cancel", role: .cancel) {}
        }
        .sheet(isPresented: $sharing) {
            ListShareSheet(list: list)
                .environment(store)
        }
        .task(id: listId) {
            // Places picked before wait. knew kinds (café, bar…) get theirs.
            if list.kind == .places { await search.fillKinds(in: store) }
        }
        .sheet(isPresented: $editingStores) {
            ListStoresSheet(listId: list.id)
                .environment(store)
                .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $discovering) {
            DiscoverSheet()
                .environment(store)
                .presentationDragIndicator(.visible)
        }
        .sheet(item: $editing) { entry in
            EntryEditor(entry: entry, showsStore: false, showsPlace: features.place,
                        isPlaces: list.kind == .places, features: features, me: me,
                        people: (share?.isGoing == true ? share?.others.filter(\.isGoing) : nil) ?? [])
                .environment(store)
                .presentationDetents([.medium, .large])
        }
        .sheet(item: $finishing) { entry in
            HowWasItSheet(entry: entry, scales: features.ratings.filter { $0.style != .votes },
                          shared: store.isShared(list.id), me: me)
                .environment(store)
        }
        .sheet(isPresented: $editingAddOns) {
            ListAddOnsView(list: list)
                .environment(store)
        }
    }

    // MARK: Shared (48.4, 48.10, 48.11)

    /// "👥 You & Angel", or "👀 You can see this · Cat shared it with you".
    private func sharedLine(_ share: Share) -> some View {
        let names = share.others.filter(\.isGoing).map(\.displayName)
        let text: String
        if share.looksOnly {
            text = "👀 You can see this · \(share.inviter?.displayName ?? "A friend") shared it with you"
        } else if share.viewOnly == true {
            text = "👀 \(Self.names(names)) can see this · only you change it"
        } else {
            text = "👥 You & \(Self.names(names))"
        }
        return Text(text)
            .font(.footnote)
            .foregroundStyle(Theme.secondaryText)
            .lineLimit(2)
    }

    /// "Angel", "Angel and Ale", "Angel, Ale and Zoe".
    static func names(_ names: [String]) -> String {
        names.isEmpty ? "the others" : joined(names)
    }

    private func name(_ id: String?, in share: Share) -> String? {
        guard let id else { return nil }
        if id == me || id == "me" || share.members.first(where: { $0.id == id })?.me == true { return "You" }
        return share.members.first { $0.id == id }?.displayName ?? friendsList.friend(id)?.displayName
    }

    /// "✓ Angel got this · 5:12 PM", "🙋 Angel's getting this", "Angel added".
    private func whoLine(_ entry: ListEntry, _ share: Share) -> String? {
        if entry.isDone {
            guard let who = name(entry.doneBy, in: share) else { return nil }
            let at = (entry.doneAt ?? entry.updatedAt).formatted(date: .omitted, time: .shortened)
            let keeps = list(of: entry)?.keepsDone == true
            return "✓ \(who) \(keeps ? "did this" : "got this") · \(at)"
        }
        let claims = store.claims(on: entry)
        if let claim = claims.first(where: { $0.by == me }) ?? claims.first {
            // On a can-see-only list the others don't see who: "Someone's getting this".
            if claim.by != me && share.looksOnly { return "🙋 Someone's getting this" }
            let who = name(claim.by, in: share) ?? "Someone"
            return who == "You" ? "🙋 You're getting this" : "🙋 \(who)'s getting this"
        }
        guard let added = name(entry.addedBy, in: share), added != "You" else { return nil }
        return "\(added) added"
    }

    /// "I'll get it" on things to get, "I'm getting this" on keep lists. Tap again to take it back.
    @ViewBuilder
    private func claimButton(_ entry: ListEntry, _ share: Share) -> some View {
        let mine = store.isClaimedByMe(entry)
        let someoneElse = store.claims(on: entry).contains { $0.by != me }
        if mine || !someoneElse {
            let keeps = list(of: entry)?.keepsDone == true
            Button {
                store.toggleClaim(entry)
                Haptics.tap()
            } label: {
                Text(mine ? "Got it 🙋" : (keeps ? "I'm getting this" : "I'll get it"))
                    .font(.caption.weight(.bold))
                    .padding(.horizontal, 9)
                    .padding(.vertical, 6)
                    .background(mine ? Theme.primarySoft : Theme.background, in: Capsule())
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(mine ? "You're getting this. Tap to take it back" : "Say you'll get it")
        }
    }

    private func tellHeading(_ share: Share) {
        heading = true
        Task {
            do {
                if let told = try await friendsList.headingToStore(share) {
                    headingNote = told == 0 ? "Nobody else is on it right now." : "Told them 🛒 Have a good trip."
                    Haptics.success()
                } else {
                    headingNote = "You told them a little while ago."
                }
            } catch {
                headingNote = "Couldn't tell them right now. Try again in a bit."
            }
            heading = false
        }
    }

    /// Ratings (one line per person) and tags under a thing (48.5).
    @ViewBuilder
    private func extras(_ entry: ListEntry, _ features: ListAddOns) -> some View {
        let lines = ListItems.lines(entry, scales: features.ratings, me: me) { person in
            friendsList.friend(person)?.displayName ?? "Someone"
        }
        ForEach(lines, id: \.who) { line in
            Text("\(line.who) \(line.text)")
                .font(.caption)
                .foregroundStyle(line.who == "You" ? Theme.text : Theme.secondaryText)
                .lineLimit(1)
        }
        if features.tags, let tags = entry.tags, !tags.isEmpty {
            HStack(spacing: 4) {
                ForEach(tags.prefix(4), id: \.self) { tag in
                    Text(tag)
                        .font(.caption2.weight(.bold))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Theme.background, in: Capsule())
                }
            }
            .padding(.top, 2)
        }
    }

    /// 👍 and how many: tap to vote, again to take it back.
    private func voteButton(_ entry: ListEntry, _ votes: RatingScale, _ features: ListAddOns) -> some View {
        let mine = ListItems.mine(entry.ratings, me: me)[votes.id] != nil
        let count = ListItems.votes(entry, scales: features.ratings)
        return Button {
            store.rate(entry, votes, mine ? nil : 1, as: me)
            Haptics.tap()
        } label: {
            Text(count > 0 ? "👍 \(count)" : "👍")
                .font(.subheadline.weight(.bold))
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(mine ? Theme.primarySoft : Theme.background, in: Capsule())
                .overlay(Capsule().strokeBorder(mine ? Theme.primary : .clear))
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(mine ? "Take back your vote, \(count) votes" : "Vote for it, \(count) votes")
    }

    /// Search and chips show on lists long enough to need them, and on any keep list.
    static func showsFilters(_ list: ItemList, count: Int) -> Bool {
        count >= 8 || (list.keepsDone && count >= 3)
    }

    private func filters(_ list: ItemList, all: [ListEntry]) -> some View {
        let features = list.features
        let tags = features.tags ? ListItems.allTags(all) : []
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(Theme.secondaryText)
                TextField("Search \(list.name)", text: $query)
                    .autocorrectionDisabled()
                if !query.isEmpty {
                    Button { query = "" } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.secondaryText)
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("Clear search")
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    if list.keepsDone {
                        filterChip("Want to", on: show == .wantTo) { show = show == .wantTo ? .all : .wantTo }
                        filterChip("Done", on: show == .done) { show = show == .done ? .all : .done }
                    }
                    if features.ratings.contains(where: { $0.style != .votes }) {
                        filterChip("⭐ Top rated", on: order == .topRated) { order = order == .topRated ? .usual : .topRated }
                    }
                    if features.hasVotes {
                        filterChip("👍 Most votes", on: order == .mostVotes) { order = order == .mostVotes ? .usual : .mostVotes }
                    }
                    ForEach(tags.prefix(8), id: \.self) { tag in
                        filterChip("🏷 \(tag)", on: pickedTags.contains(tag)) {
                            if pickedTags.contains(tag) { pickedTags.remove(tag) } else { pickedTags.insert(tag) }
                        }
                    }
                }
            }
        }
    }

    private func filterChip(_ title: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button {
            withAnimation(.snappy) { action() }
            Haptics.tap()
        } label: {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(on ? Theme.onPrimary : Theme.text)
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(on ? Theme.primary : Theme.surface, in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    /// The list's name, wrapping to 2 lines (tap for all of it), and a quiet
    /// "Made Mar 3 · updated today" (48.16).
    private func titleHeader(_ list: ItemList) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(list.name)
                .font(.largeTitle.weight(.bold))
                .foregroundStyle(Theme.text)
                .lineLimit(showsFullName ? nil : 2)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .onTapGesture { withAnimation { showsFullName.toggle() } }
                .accessibilityAddTraits(.isHeader)
            Text(ListsHome.stamp(made: list.createdAt, updated: store.lastChange(of: list), now: Date(), calendar: .current))
                .font(.caption2)
                .foregroundStyle(Theme.secondaryText.opacity(0.8))
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .padding(.leading, -4)
        .padding(.bottom, 4)
    }

    /// Once, on a list from before types (48.16): what it became, and a way to change it.
    private func typeCheck(_ list: ItemList, count: Int) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("\(list.type.emoji) This is now a \(list.type.title) list")
                .font(.subheadline.weight(.bold))
            Text(count == 0 ? list.type.blurb
                 : "Everything on it moved over: \(count == 1 ? "1 thing" : "\(count) things"), notes and places. \(list.type.blurb)")
                .font(.caption)
                .foregroundStyle(Theme.secondaryText)
            HStack(spacing: 8) {
                Button("Looks good") {
                    store.setStyle(list.type, of: list)
                    Haptics.tap()
                }
                .buttonStyle(.borderedProminent)
                Button("Change type") {
                    store.setStyle(list.type == .keep ? .gone : .keep, of: list)
                    Haptics.tap()
                }
                .buttonStyle(.bordered)
            }
            .font(.subheadline.weight(.semibold))
        }
        .padding(.vertical, 4)
        .listRowBackground(Theme.surface)
    }

    /// A small line under the title, not a box, so stores never look like items:
    /// "📍 Pops up at H-E-B and Target", or "📍 Add a store". Tap to edit.
    private func storesLine(_ list: ItemList) -> some View {
        let stores = list.stores ?? []
        return Button { editingStores = true } label: {
            Text(stores.isEmpty ? "📍 Add a store" : "📍 Pops up at \(Self.joined(stores))")
                .font(.footnote)
                .foregroundStyle(stores.isEmpty ? Theme.primary : Theme.secondaryText)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .textCase(nil)
        .accessibilityHint("Choose the stores where this list shows up")
    }

    /// "H-E-B", "H-E-B and Target", "H-E-B, Target and Costco".
    static func joined(_ names: [String]) -> String {
        guard names.count > 1 else { return names.first ?? "" }
        return names.dropLast().joined(separator: ", ") + " and " + names.last!
    }

    private func row(_ entry: ListEntry, showsStore: Bool) -> some View {
        let share = store.share(for: entry.listId)
        let looksOnly = share?.looksOnly == true
        let shared = share.map { $0.isGoing && !$0.others.isEmpty } ?? false
        return HStack(spacing: 12) {
            if !looksOnly {
            Button {
                ListUse.record(entry.listId)
                if let owner = list(of: entry), owner.keepsDone, !entry.isDone,
                   owner.features.ratings.contains(where: { $0.style != .votes }) {
                    Haptics.tap()
                    finishing = entry
                    return
                }
                store.toggle(entry)
                if !entry.isDone { Haptics.success() } else { Haptics.tap() }
            } label: {
                Image(systemName: entry.isDone ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(entry.isDone ? Theme.primary : Theme.secondaryText)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(entry.isDone ? "Uncheck" : "Check off")
            }

            Button {
                if !looksOnly { editing = entry }
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(ListItems.title(entry, quantity: list(of: entry)?.features.quantity ?? false))
                            .strikethrough(entry.isDone && entry.lovedAt == nil)
                            .foregroundStyle(entry.isDone && entry.lovedAt == nil ? Theme.secondaryText : Theme.text)
                        if entry.lovedAt != nil {
                            Image(systemName: "heart.fill")
                                .font(.caption)
                                .foregroundStyle(Theme.primary)
                                .accessibilityLabel("Loved it")
                        }
                    }
                    if let detail = detail(entry, showsStore: showsStore) {
                        Text(detail)
                            .font(.caption)
                            .foregroundStyle(Theme.secondaryText)
                            .lineLimit(2)
                    }
                    if let features = list(of: entry)?.features {
                        extras(entry, features)
                    }
                    if shared, let share, let who = whoLine(entry, share) {
                        Text(who)
                            .font(.caption)
                            .foregroundStyle(Theme.secondaryText)
                            .lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if let features = list(of: entry)?.features,
               let votes = features.ratings.first(where: { $0.style == .votes }), !looksOnly {
                voteButton(entry, votes, features)
            }
            if shared, !entry.isDone, let share {
                claimButton(entry, share)
            }
        }
        .listRowBackground(Theme.surface)
        .swipeActions(edge: .trailing) {
            if !looksOnly {
                Button(role: .destructive) {
                    store.delete(entry)
                } label: {
                    Label("Delete", systemImage: "trash")
                }
            }
        }
        .swipeActions(edge: .leading) {
            if list(of: entry)?.kind == .places {
                Button {
                    store.setLoved(entry, entry.lovedAt == nil)
                    Haptics.success()
                } label: {
                    Label(entry.lovedAt == nil ? "Loved it" : "Unlove",
                          systemImage: entry.lovedAt == nil ? "heart" : "heart.slash")
                }
                .tint(Theme.primary)
            }
        }
    }

    private func detail(_ entry: ListEntry, showsStore: Bool) -> String? {
        let isShopping = list(of: entry)?.kind == .shopping
        let features = list(of: entry)?.features ?? ListAddOns()
        let kind = entry.place?.category.flatMap { $0.isEmpty ? nil : $0.capitalized }
        let parts = [showsStore ? entry.store.map { "at \($0)" } : nil,
                     features.forWho ? entry.forWho.map { "for \($0)" } : nil,
                     isShopping ? nil : kind, isShopping ? nil : entry.place?.address,
                     features.link ? ListItems.host(entry.link).map { "🔗 \($0)" } : nil, entry.note]
            .compactMap { $0 }.filter { !$0.isEmpty }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private func list(of entry: ListEntry) -> ItemList? {
        store.lists.first { $0.id == entry.listId }
    }

    private func placeholder(_ list: ItemList) -> String {
        switch list.kind {
        case .shopping: return "Add something to get…"
        case .places: return "Add a place…"
        case .packing: return "Add something to bring…"
        case .ideas: return "Add an idea…"
        case .general: return "Add something…"
        }
    }

    private func add(_ place: Place, to list: ItemList) {
        guard var entry = store.addEntry(place.name, to: list) else { return }
        ListUse.record(list.id)
        entry.place = place
        store.update(entry)
        newText = ""
        adding = true
        Haptics.tap()
    }

    private func add(to list: ItemList) {
        guard store.addEntry(newText, to: list) != nil else { return }
        ListUse.record(list.id)
        newText = ""
        adding = true  // keep typing the next one
        Haptics.tap()
    }

    /// Shopping lists: one section per store ("Anywhere" last). Others: one section.
    struct EntryGroup: Identifiable {
        let title: String?
        let entries: [ListEntry]
        var id: String { title ?? "" }
    }

    static func groups(_ entries: [ListEntry], byStore: Bool) -> [EntryGroup] {
        guard byStore, entries.contains(where: { $0.store != nil }) else {
            return entries.isEmpty ? [] : [EntryGroup(title: nil, entries: entries)]
        }
        let named = Dictionary(grouping: entries.filter { $0.store != nil }, by: { $0.store!.capitalized })
        var out = named.keys.sorted().map { EntryGroup(title: $0, entries: named[$0]!) }
        let anywhere = entries.filter { $0.store == nil }
        if !anywhere.isEmpty { out.append(EntryGroup(title: "Anywhere", entries: anywhere)) }
        return out
    }
}

/// Edit one thing on a list.
private struct EntryEditor: View {
    let entry: ListEntry
    let showsStore: Bool
    let showsPlace: Bool
    var isPlaces = false
    var features = ListAddOns()
    var me = "me"
    /// Others on a shared list: a gift for one of them stays hidden from them (48.10).
    var people: [Share.Member] = []

    @Environment(ItemStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var text: String
    @State private var place: String
    @State private var note: String
    @State private var whereText: String
    @State private var spot: Place?
    @State private var loved: Bool
    @State private var link: String
    @State private var quantity: Int
    @State private var tagText: String
    @State private var forWho: String
    @State private var myRatings: [String: Int]
    @State private var planning: AddStart?
    @State private var forAccount: String?

    init(entry: ListEntry, showsStore: Bool, showsPlace: Bool, isPlaces: Bool = false,
         features: ListAddOns = ListAddOns(), me: String = "me", people: [Share.Member] = []) {
        self.entry = entry
        self.showsStore = showsStore
        self.showsPlace = showsPlace
        self.isPlaces = isPlaces
        self.features = features
        self.me = me
        self.people = people
        _forAccount = State(initialValue: entry.forAccount)
        _link = State(initialValue: entry.link ?? "")
        _quantity = State(initialValue: entry.quantity ?? 1)
        _tagText = State(initialValue: (entry.tags ?? []).joined(separator: ", "))
        _forWho = State(initialValue: entry.forWho ?? "")
        _myRatings = State(initialValue: ListItems.mine(entry.ratings, me: me))
        _loved = State(initialValue: entry.lovedAt != nil)
        _text = State(initialValue: entry.text)
        _place = State(initialValue: entry.store ?? "")
        _note = State(initialValue: entry.note ?? "")
        _whereText = State(initialValue: entry.place?.label ?? "")
        _spot = State(initialValue: entry.place)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("What", text: $text)
                    if showsStore {
                        PlaceField(prompt: "Where from? (Target, Fresh-Mart…)", text: $place, place: $spot, fill: { $0.name })
                            .textInputAutocapitalization(.words)
                    }
                    TextField("Note (optional)", text: $note, axis: .vertical)
                    if isPlaces {
                        Toggle(isOn: $loved) {
                            Label("Loved it", systemImage: loved ? "heart.fill" : "heart")
                        }
                    }
                } footer: {
                    if isPlaces {
                        Text("Places you loved come first when wait. suggests somewhere to go. Notes like \"great brunch\" help too.")
                    }
                }
                addOnFields
                if showsPlace {
                    Section {
                        PlaceField(prompt: "Find it on the map", text: $whereText, place: $spot)
                        if let spot {
                            PlaceMapPreview(place: spot, height: 140)
                                .listRowInsets(EdgeInsets())
                        }
                    } header: {
                        Text("Where is it?")
                    } footer: {
                        Text("Pick it from the list, and plans there get the address and directions.")
                    }
                }
                let links = DetailLinks.find(location: nil, note: note, place: spot)
                if !links.isEmpty {
                    Section {
                        ForEach(links) { link in
                            DetailLinkRow(link: link)
                        }
                    }
                }
                if features.plan {
                    Section {
                        Button {
                            planning = AddStart(title: text.trimmingCharacters(in: .whitespacesAndNewlines),
                                                place: spot?.label ?? (whereText.isEmpty ? nil : whereText))
                        } label: {
                            Label("Plan it", systemImage: "calendar.badge.plus")
                        }
                    } footer: {
                        Text("Makes a plan for it. It stays on the list.")
                    }
                }
                Section {
                    Button("Delete", role: .destructive) {
                        store.delete(entry)
                        dismiss()
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle("Edit")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        var changed = entry
                        changed.text = text.trimmingCharacters(in: .whitespacesAndNewlines)
                        changed.store = place
                        changed.note = note
                        let typed = showsPlace ? whereText : place
                        changed.place = typed.trimmingCharacters(in: .whitespaces).isEmpty ? nil : spot
                        if features.link { changed.link = link }
                        if features.quantity { changed.quantity = quantity }
                        if features.tags { changed.tags = ListItems.tags(from: tagText) }
                        if features.forWho {
                            changed.forWho = forWho
                            changed.forAccount = forAccount
                        }
                        if !features.ratings.isEmpty {
                            var all = changed.ratings ?? [:]
                            var mine = all[me] ?? all["me"] ?? [:]
                            for scale in features.ratings where scale.style != .votes {
                                mine[scale.id] = myRatings[scale.id].flatMap { $0 > 0 ? $0 : nil }
                            }
                            if me != "me" { all["me"] = nil }
                            all[me] = mine.isEmpty ? nil : mine
                            if all != (entry.ratings ?? [:]) { changed.ratedAt = Date() }
                            changed.ratings = all.isEmpty ? nil : all
                        }
                        if isPlaces, loved != (entry.lovedAt != nil) {
                            changed.lovedAt = loved ? (entry.lovedAt ?? Date()) : nil
                            if loved {
                                changed.isDone = true
                                changed.doneAt = entry.doneAt ?? Date()
                            }
                        }
                        guard !changed.text.isEmpty else { return }
                        store.update(changed)
                        dismiss()
                    }
                }
            }
        }
        .tint(Theme.primary)
        .sheet(item: $planning) { start in
            AddView(start: start)
        }
    }

    /// The fields this list's add-ons turn on (48.3).
    @ViewBuilder private var addOnFields: some View {
        let scored = features.ratings.filter { $0.style != .votes }
        if !scored.isEmpty {
            Section {
                ForEach(scored) { scale in
                    RatingPicker(scale: scale, value: Binding(
                        get: { myRatings[scale.id] ?? 0 },
                        set: { myRatings[scale.id] = $0 }))
                }
            } header: {
                Text("Your rating")
            }
        }
        if features.link || features.quantity || features.tags || features.forWho {
            Section {
                if features.link {
                    TextField("🔗 Link", text: $link)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    if let url = ListItems.url(link) {
                        Link(destination: url) {
                            Label("Open \(ListItems.host(link) ?? "link")", systemImage: "arrow.up.right.square")
                        }
                    }
                }
                if features.quantity {
                    Stepper(value: $quantity, in: 1...99) {
                        Text(quantity > 1 ? "× \(quantity)" : "How many: 1")
                    }
                }
                if features.tags {
                    TextField("🏷 Tags (date night, quick)", text: $tagText)
                        .textInputAutocapitalization(.never)
                }
                if features.forWho {
                    TextField("🙂 For / with who", text: $forWho)
                        .textInputAutocapitalization(.words)
                        .onChange(of: forWho) { _, name in
                            // Typed someone else: it's not hidden from anyone anymore.
                            if let picked = people.first(where: { $0.id == forAccount }), picked.displayName != name {
                                forAccount = nil
                            }
                        }
                    if !people.isEmpty {
                        Menu {
                            ForEach(people) { person in
                                Button(person.displayName) {
                                    forAccount = person.id
                                    forWho = person.displayName
                                }
                            }
                            if forAccount != nil {
                                Button("Nobody on the list", role: .destructive) { forAccount = nil }
                            }
                        } label: {
                            Label(forAccount.flatMap { id in people.first { $0.id == id }?.displayName }
                                    .map { "For \($0): hidden from them" } ?? "For someone on the list?",
                                  systemImage: forAccount == nil ? "eye" : "eye.slash")
                        }
                    }
                }
            } footer: {
                if features.forWho, forAccount != nil {
                    Text("They're on this list, but they'll never see this or who's getting it.")
                }
            }
        }
    }
}

/// Tap the icons to rate: ⭐⭐⭐⭐☆. Tap the same one again to take it off.
struct RatingPicker: View {
    let scale: RatingScale
    @Binding var value: Int

    var body: some View {
        HStack {
            Text(scale.name)
                .font(.body.weight(.semibold))
            Spacer()
            switch scale.style {
            case .ten:
                Stepper(value: $value, in: 0...10) {
                    Text(value == 0 ? "–" : "\(value)/10")
                        .font(.body.weight(.bold))
                }
                .fixedSize()
            case .yesNo:
                HStack(spacing: 6) {
                    ForEach(1...3, id: \.self) { n in
                        Button(scale.style.text(n)) { value = value == n ? 0 : n }
                            .buttonStyle(.bordered)
                            .tint(value == n ? Theme.primary : Theme.secondaryText)
                    }
                }
            default:
                HStack(spacing: 4) {
                    ForEach(1...scale.style.top, id: \.self) { n in
                        Button {
                            value = value == n ? 0 : n
                            Haptics.tap()
                        } label: {
                            Text(scale.style.icon ?? "⭐")
                                .font(.title3)
                                .opacity(n <= value ? 1 : 0.25)
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel("\(n) of \(scale.style.top)")
                    }
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(scale.name)
    }
}
