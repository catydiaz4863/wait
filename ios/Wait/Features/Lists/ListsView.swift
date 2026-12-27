import SwiftUI

/// The Lists tab: groceries, restaurants to try, packing… plus templates to start one.
struct ListsView: View {
    @Environment(ItemStore.self) private var store
    @State private var path: [String] = []
    @AppStorage(FreshStart.key) private var freshStart = false
    @AppStorage(FirstVisitHint.Place.lists.key) private var hintSeen = false
    @State private var naming = false
    /// Made with "People or a circle": share it next.
    @State private var sharingNew: ItemList?
    @State private var router = AppRouter.shared
    /// "Show me" on What's new: ✅ To-dos glows for a moment (50.2).
    @State private var glowing = false
    @State private var query = ""
    @State private var sorting = false
    @State private var expanded: Set<ListsHome.Kind> = []
    @State private var uses: [String: [Date]] = [:]
    @AppStorage("listsSort") private var sortRaw = ListsHome.Sort.mostUsed.rawValue
    @AppStorage("listsFirst") private var firstRaw = ListsHome.First.shared.rawValue
    /// Sections I folded: "shared,mine".
    @AppStorage("listsFolded") private var foldedRaw = ""
    /// "My order": list ids, top to bottom.
    @AppStorage("listsOrder") private var orderRaw = ""
    // Cleaning out (50.8): swipe a list, or Select a few.
    @State private var selecting = false
    @State private var picked: Set<String> = []
    @State private var confirming: [ItemList] = []
    @State private var leaving: Share?
    /// 🗑 Deleted, with Undo for a few seconds: here or from inside the list.
    @State private var undos = ListUndo.shared
    private var undo: ListUndo.Pending? { undos.pending }
    @State private var friends = Friends.shared

    /// "🗑 Deleted Books · Undo", for a few seconds.

    private var sort: ListsHome.Sort { ListsHome.Sort(rawValue: sortRaw) ?? .mostUsed }
    private var first: ListsHome.First { ListsHome.First(rawValue: firstRaw) ?? .shared }
    private var folded: Set<String> { Set(foldedRaw.split(separator: ",").map(String.init)) }
    private var order: [String] { orderRaw.split(separator: ",").map(String.init) }

    var body: some View {
        NavigationStack(path: $path) {
            List {
                // New since the new setup: once, the one thing worth knowing here.
                if freshStart && !hintSeen {
                    Section { FirstVisitHint(.lists) }
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 16))
                }
                Section {
                    HStack(spacing: 10) {
                        HStack(spacing: 8) {
                            Image(systemName: "magnifyingglass")
                                .foregroundStyle(Theme.secondaryText)
                            TextField("Search all lists", text: $query)
                                .submitLabel(.search)
                                .autocorrectionDisabled()
                            if !query.isEmpty {
                                Button {
                                    query = ""
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .foregroundStyle(Theme.secondaryText)
                                }
                                .buttonStyle(.borderless)
                                .accessibilityLabel("Clear search")
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 9)
                        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        if query.isEmpty, !store.lists.isEmpty {
                            Button {
                                sorting = true
                            } label: {
                                Label(sort.title, systemImage: "arrow.up.arrow.down")
                                    .font(.subheadline.weight(.semibold))
                                    .lineLimit(1)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 9)
                                    .background(Theme.surface, in: Capsule())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Sort lists: \(sort.title)")
                        }
                    }
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0))
                }

                if !query.isEmpty {
                    searchResults
                } else {
                    homeSections
                }

            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle("Lists")
            .navigationDestination(for: String.self) { id in
                if id == TodosView.routeId {
                    TodosView(now: Date(), standalone: false)
                } else {
                    ListDetailView(listId: id)
                }
            }
            .toolbar {
                if selecting {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { stopSelecting() }
                    }
                    ToolbarItem(placement: .principal) {
                        Text(picked.isEmpty ? "Pick lists" : "\(picked.count) picked").font(.headline)
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        let all = Set(store.lists.map(\.id))
                        Button(picked == all ? "None" : "All") { picked = picked == all ? [] : all }
                    }
                } else {
                    if !store.lists.isEmpty {
                        ToolbarItem(placement: .topBarLeading) {
                            Button("Select") {
                                withAnimation { selecting = true }
                                query = ""
                            }
                        }
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            naming = true
                        } label: {
                            Image(systemName: "plus")
                        }
                        .accessibilityLabel("New list")
                    }
                }
            }
            .safeAreaInset(edge: .bottom) { bottomBar }
            // Only shared lists ask (they go for everyone). A box in the middle, not a bubble
            // pointing at the wrong place. Mine just go, with Undo.
            .alert(confirmTitle, isPresented: Binding(get: { !confirming.isEmpty }, set: { if !$0 { confirming = [] } })) {
                Button(confirming.count == 1 ? "Delete list" : "Delete \(confirming.count) lists", role: .destructive) {
                    delete(confirming)
                    confirming = []
                }
                Button("Cancel", role: .cancel) { confirming = [] }
            } message: {
                Text("Shared lists are deleted for everyone on them.")
            }
            .alert("Leave \(leaving?.listName ?? "this list")?", isPresented: Binding(get: { leaving != nil }, set: { if !$0 { leaving = nil } })) {
                Button("Leave", role: .destructive) {
                    if let share = leaving { leave([share]) }
                    leaving = nil
                }
                Button("Cancel", role: .cancel) { leaving = nil }
            } message: {
                Text("It goes away from your lists. The others keep it.")
            }
            .sheet(isPresented: $naming) {
                NewListView { list, share in
                    path.append(list.id)
                    if share { sharingNew = list }
                }
                .environment(store)
            }
            .sheet(item: $sharingNew) { list in
                ListShareSheet(list: list)
                    .environment(store)
            }
            .sheet(isPresented: $sorting) {
                ListSortSheet(sortRaw: $sortRaw, firstRaw: $firstRaw, orderRaw: $orderRaw)
                    .environment(store)
            }
            .onAppear { uses = ListUse.all() }
            .onChange(of: path) { _, _ in uses = ListUse.all() }
        }
        .tint(Theme.primary)
        .onChange(of: router.highlightTodos) { _, tap in
            guard tap != nil else { return }
            path = []
            query = ""
            withAnimation(.easeOut(duration: 0.4)) { glowing = true }
            Task {
                try? await Task.sleep(for: .seconds(3))
                withAnimation(.easeIn(duration: 0.6)) { glowing = false }
                router.highlightTodos = nil
            }
        }
    }

    // MARK: Sections (48.1)

    @ViewBuilder private var homeSections: some View {
        let home = ListsHome.build(store.lists, isShared: { store.isShared($0) }, sort: sort, first: first,
                                   use: uses, order: order, now: Date())
        ForEach(home.sections) { section in
            if section.kind == .pinned {
                Section {
                    // ✅ To-dos: always first, can't be deleted or moved (49.1).
                    if !selecting {
                    NavigationLink(value: TodosView.routeId) {
                        TodosRow(groups: TodoGroups.build(store.items, letGo: Missed.letGoIds(),
                                                          now: Date(), calendar: .current))
                    }
                    .listRowBackground(Theme.surface)
                    .overlay {
                        if glowing {
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(Theme.primary, lineWidth: 3)
                                .shadow(color: Theme.primary.opacity(0.6), radius: 8)
                                .padding(-6)
                                .allowsHitTesting(false)
                        }
                    }
                    }
                    ForEach(section.lists) { list in listLink(list) }
                } header: {
                    Text(ListsHome.Kind.pinned.title.uppercased())
                        .font(.caption.weight(.bold))
                } footer: {
                    if glowing {
                        Text("👆 Here it is. Everything you need to do, in one place.")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Theme.text)
                    }
                }
            } else if !section.lists.isEmpty {
                let isFolded = folded.contains(section.kind.rawValue)
                let isOpen = expanded.contains(section.kind)
                let cut = ListsHome.visible(section.lists, kind: section.kind, expanded: isOpen)
                Section {
                    if !isFolded {
                        ForEach(cut.shown) { list in listLink(list) }
                        if cut.hidden > 0 {
                            Button("＋ \(cut.hidden) more") {
                                withAnimation { _ = expanded.insert(section.kind) }
                            }
                            .font(.subheadline.weight(.bold))
                            .frame(maxWidth: .infinity)
                            .listRowBackground(Theme.surface)
                        } else if isOpen {
                            Button("Show less") {
                                withAnimation { _ = expanded.remove(section.kind) }
                            }
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .listRowBackground(Theme.surface)
                        }
                    }
                } header: {
                    Button {
                        withAnimation { toggleFold(section.kind) }
                    } label: {
                        HStack {
                            Text("\(section.kind.title.uppercased()) · \(section.lists.count)")
                                .font(.caption.weight(.bold))
                            Spacer()
                            Image(systemName: isFolded ? "chevron.right" : "chevron.down")
                                .font(.caption.weight(.bold))
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(Theme.secondaryText)
                    .accessibilityLabel("\(section.kind.title), \(section.lists.count) lists")
                    .accessibilityHint(isFolded ? "Shows them" : "Folds them away")
                }
            }
        }
        if store.lists.isEmpty {
            Section {
                Text(brand: "Lists hold the stuff that isn't on your schedule: groceries, places to try, packing, gift ideas. Tell wait. \u{201C}need eggs\u{201D} or \u{201C}I want to try that ramen place\u{201D} and it files it for you.")
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondaryText)
                    .listRowBackground(Theme.surface)
            }
        } else {
            Section {
                EmptyView()
            } footer: {
                Text("Hold a list to pin it, swipe left to delete it. 🛒 to get · ✅ to do · 📒 to try & keep.")
            }
        }
    }

    @ViewBuilder
    private func listLink(_ list: ItemList) -> some View {
        let mine = store.entries.filter { $0.listId == list.id }
        let open = mine.filter { !$0.isDone }.count
        let row = ListRow(list: list, subtitle: ListsHome.subtitle(list, open: open, done: mine.count - open),
                          shared: store.isShared(list.id))
        if selecting {
            let on = picked.contains(list.id)
            Button {
                if on { picked.remove(list.id) } else { picked.insert(list.id) }
                Haptics.tap()
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: on ? "checkmark.circle.fill" : "circle")
                        .font(.title3)
                        .foregroundStyle(on ? Theme.primary : Theme.secondaryText)
                    row
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .listRowBackground(Theme.surface)
            .accessibilityAddTraits(on ? .isSelected : [])
        } else {
            linked(list, row: row)
        }
    }

    private func linked(_ list: ItemList, row: ListRow) -> some View {
        let theirs = theirShare(list)
        return NavigationLink(value: list.id) { row }
        .listRowBackground(Theme.surface)
        // Swipe right to pin, like Notes (51); left to delete or leave.
        .swipeActions(edge: .leading, allowsFullSwipe: true) {
            Button {
                withAnimation { store.setPinned(list, list.pinnedAt == nil) }
                Haptics.tap()
            } label: {
                Label(list.pinnedAt == nil ? "Pin" : "Unpin", systemImage: list.pinnedAt == nil ? "pin.fill" : "pin.slash.fill")
            }
            .tint(.orange)
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button(role: .destructive) {
                if let theirs {
                    leaving = theirs
                } else if store.isShared(list.id) {
                    confirming = [list]
                } else {
                    delete([list])
                }
            } label: {
                Label(theirs == nil ? "Delete" : "Leave", systemImage: theirs == nil ? "trash" : "rectangle.portrait.and.arrow.right")
            }
        }
        .contextMenu {
            Button {
                store.setPinned(list, list.pinnedAt == nil)
                Haptics.tap()
            } label: {
                Label(list.pinnedAt == nil ? "Pin to the top" : "Unpin", systemImage: list.pinnedAt == nil ? "pin" : "pin.slash")
            }
        }
    }

    // MARK: Cleaning out (50.8)

    /// A list someone else shared with me: I leave it instead of deleting it for them.
    private func theirShare(_ list: ItemList) -> Share? {
        guard let share = store.share(for: list.id), !share.isMine else { return nil }
        return share
    }

    private var confirmTitle: String {
        guard confirming.count == 1, let list = confirming.first else { return "Delete \(confirming.count) lists and everything on them?" }
        let count = store.entries.filter { $0.listId == list.id }.count
        return count == 0 ? "Delete \(list.name)?" : "Delete \(list.name) and its \(count == 1 ? "1 thing" : "\(count) things")?"
    }

    @ViewBuilder private var bottomBar: some View {
        if selecting {
            let lists = store.lists.filter { picked.contains($0.id) }
            HStack(spacing: 8) {
                Button {
                    let pin = lists.contains { $0.pinnedAt == nil }
                    for list in lists { store.setPinned(list, pin) }
                    Haptics.tap()
                    stopSelecting()
                } label: {
                    Label(lists.contains { $0.pinnedAt == nil } ? "Pin" : "Unpin", systemImage: "pin")
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.bordered)
                Button(role: .destructive) {
                    let theirs = lists.compactMap { theirShare($0) }
                    leave(theirs)
                    let mine = lists.filter { theirShare($0) == nil }
                    delete(mine.filter { !store.isShared($0.id) })
                    let shared = mine.filter { store.isShared($0.id) }
                    if !shared.isEmpty { confirming = shared }
                    stopSelecting()
                } label: {
                    Text(lists.isEmpty ? "Delete" : "Delete \(lists.count)")
                        .fontWeight(.bold)
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.borderedProminent)
                .tint(.red)
            }
            .disabled(lists.isEmpty)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .background(Theme.background)
        } else if let undo {
            HStack {
                Text(undo.text)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                Spacer()
                Button("Undo") {
                    for (id, stamp) in undo.deleted { store.restore(id, deletedAt: stamp) }
                    undos.pending = nil
                    Haptics.tap()
                }
                .fontWeight(.bold)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .padding(.horizontal, 16)
            .padding(.bottom, 8)
            .transition(.move(edge: .bottom).combined(with: .opacity))
            .task(id: undo.id) {
                try? await Task.sleep(for: .seconds(6))
                withAnimation { if undos.pending?.id == undo.id { undos.pending = nil } }
            }
        }
    }

    private func stopSelecting() {
        withAnimation { selecting = false }
        picked = []
    }

    /// Deleted, with Undo for a few seconds. Shared ones are gone for everyone, so no Undo.
    private func delete(_ lists: [ItemList]) {
        guard !lists.isEmpty else { return }
        var deleted: [String: Date] = [:]
        for list in lists {
            let shared = store.isShared(list.id)
            let stamp = store.delete(list)
            ListUse.forget(list.id)
            if !shared { deleted[list.id] = stamp }
        }
        Haptics.success()
        guard !deleted.isEmpty else { return }
        let text = lists.count == 1 ? "🗑 Deleted \(lists[0].name)" : "🗑 Deleted \(lists.count) lists"
        withAnimation { undos.pending = .init(text: text, deleted: deleted) }
    }

    private func leave(_ shares: [Share]) {
        guard !shares.isEmpty else { return }
        Task {
            for share in shares { try? await friends.answer(share, going: false) }
        }
        Haptics.tap()
    }

    private func toggleFold(_ kind: ListsHome.Kind) {
        var set = folded
        if set.contains(kind.rawValue) { set.remove(kind.rawValue) } else { set.insert(kind.rawValue) }
        foldedRaw = set.sorted().joined(separator: ",")
    }

    // MARK: Search (48.13)

    @ViewBuilder private var searchResults: some View {
        let todos = ListSearch.todos(query, items: store.items)
        let groups = ListSearch.groups(query, lists: store.lists, entries: store.entries)
        if todos.isEmpty && groups.isEmpty {
            Section {
                Text("Nothing on your lists matches \u{201C}\(query.trimmingCharacters(in: .whitespaces))\u{201D}.")
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondaryText)
                    .listRowBackground(Theme.surface)
            }
        }
        if !todos.isEmpty {
            Section {
                ForEach(todos.prefix(10)) { item in
                    NavigationLink(value: TodosView.routeId) {
                        SearchHit(title: item.title, detail: item.status == .open ? "To-do" : "Done")
                    }
                    .listRowBackground(Theme.surface)
                }
            } header: {
                Text("✅ TO-DOS").font(.caption.weight(.bold))
            }
        }
        ForEach(groups) { group in
            Section {
                if group.entries.isEmpty {
                    NavigationLink(value: group.list.id) {
                        SearchHit(title: group.list.name, detail: "The list")
                    }
                    .listRowBackground(Theme.surface)
                }
                ForEach(group.entries.prefix(10)) { entry in
                    NavigationLink(value: group.list.id) {
                        SearchHit(title: entry.text.isEmpty ? (entry.note ?? "📸") : entry.text,
                                  detail: hitDetail(entry, in: group.list))
                    }
                    .listRowBackground(Theme.surface)
                }
            } header: {
                Text(group.list.name.uppercased())
                    .font(.caption.weight(.bold))
                    .lineLimit(1)
            }
        }
    }

    private func hitDetail(_ entry: ListEntry, in list: ItemList) -> String {
        let state: String
        if list.isDiary {
            state = Diary.longDay(Diary.date(entry, calendar: .current), calendar: .current)
        } else if entry.isDone {
            let day = (entry.doneAt ?? entry.updatedAt).formatted(.dateTime.month(.abbreviated).day())
            state = list.keepsDone ? "Done \(day)" : "Checked \(day)"
        } else {
            state = "On the list"
        }
        return [state, entry.note].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

/// ✅ To-dos at the top of Lists: "2 today · 3 this week · 6 anytime".
private struct TodosRow: View {
    let groups: TodoGroups

    var body: some View {
        HStack(spacing: 14) {
            Text("✅")
                .font(.system(size: 22))
                .frame(width: 44, height: 44)
                .background(Theme.primarySoft, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            VStack(alignment: .leading, spacing: 3) {
                Text("To-dos")
                    .font(.body.weight(.bold))
                Text(subtitle)
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondaryText)
            }
            Spacer(minLength: 0)
            Image(systemName: "pin.fill")
                .font(.caption)
                .foregroundStyle(Theme.secondaryText)
                .accessibilityLabel("Pinned")
        }
        .padding(.vertical, 2)
    }

    private var subtitle: String {
        var parts: [String] = []
        if !groups.today.isEmpty { parts.append("\(groups.today.count) today") }
        let week = groups.thisWeek.count + groups.later.count
        if week > 0 { parts.append(groups.later.isEmpty ? "\(week) this week" : "\(week) coming up") }
        if !groups.anytime.isEmpty { parts.append("\(groups.anytime.count) anytime") }
        return parts.isEmpty ? "All clear ✨" : parts.joined(separator: " · ")
    }
}

/// A list in the overview: icon, name, how much is left and 📌 (48.1). No types (51).
private struct ListRow: View {
    let list: ItemList
    let subtitle: String
    let shared: Bool

    var body: some View {
        HStack(spacing: 14) {
            ListIcon(list: list)
            VStack(alignment: .leading, spacing: 3) {
                Text(list.name)
                    .font(.body.weight(.semibold))
                    .lineLimit(2)
                Text(shared ? "👥 \(subtitle)" : subtitle)
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondaryText)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            if list.pinnedAt != nil {
                Image(systemName: "pin.fill")
                    .font(.caption)
                    .foregroundStyle(Theme.secondaryText)
                    .accessibilityLabel("Pinned")
            }
        }
        .padding(.vertical, 2)
    }
}

/// A search result: what matched and where it stands.
private struct SearchHit: View {
    let title: String
    let detail: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.body.weight(.semibold))
                .lineLimit(2)
            Text(detail)
                .font(.caption)
                .foregroundStyle(Theme.secondaryText)
                .lineLimit(1)
        }
    }
}

/// The rounded icon tile lists use: an SF Symbol or an emoji. With no icon picked
/// ("just the name"), nothing at all.
struct ListIcon: View {
    let look: ItemList.Look
    var size: CGFloat = 44

    init(list: ItemList, size: CGFloat = 44) {
        look = list.look
        self.size = size
    }

    init(look: ItemList.Look, size: CGFloat = 44) {
        self.look = look
        self.size = size
    }

    var body: some View {
        switch look {
        case .none:
            EmptyView()
        case .symbol(let symbol):
            tile {
                Image(systemName: symbol)
                    .font(.system(size: size * 0.42, weight: .semibold))
                    .foregroundStyle(Theme.onComplementary)
            }
        case .emoji(let emoji):
            tile {
                Text(emoji)
                    .font(.system(size: size * 0.5))
                    .minimumScaleFactor(0.5)
            }
        }
    }

    private func tile(@ViewBuilder _ content: () -> some View) -> some View {
        content()
            .frame(width: size, height: size)
            .background(Theme.complementarySoft, in: RoundedRectangle(cornerRadius: size * 0.27, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: size * 0.27, style: .continuous).strokeBorder(Theme.outline))
    }
}

/// A list's icon inline, beside text (no tile): a symbol in the given style, or the emoji.
struct ListGlyph<S: ShapeStyle>: View {
    let list: ItemList
    var font: Font = .subheadline.weight(.semibold)
    var style: S

    var body: some View {
        switch list.look {
        case .none:
            EmptyView()
        case .symbol(let symbol):
            Image(systemName: symbol)
                .font(font)
                .foregroundStyle(style)
        case .emoji(let emoji):
            Text(emoji)
                .font(font)
        }
    }
}

/// A "start one" tile, in Lists and Habits.
struct TemplateTile: View {
    let title: String
    /// An SF Symbol, used when there's no emoji.
    let icon: String
    var emoji: String? = nil
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 8) {
                if let emoji {
                    Text(emoji)
                        .font(.title2)
                } else {
                    Image(systemName: icon)
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(Theme.primary)
                }
                Text(title)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Theme.text)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity, minHeight: 84)
            .padding(.horizontal, 6)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}
