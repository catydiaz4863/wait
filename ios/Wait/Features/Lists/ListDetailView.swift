import SwiftUI

/// One list: add at the top, tap the circle to check off, tap a thing to edit it.
/// Shopping lists can have stores: at any of them (if it's in My places) the whole
/// list comes up. Items themselves don't belong to a store.
struct ListDetailView: View {
    let listId: String

    @Environment(ItemStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var editing: ListEntry?
    /// Tap a thing on a shared list (54.2): its little card.
    @State private var carding: ListEntry?
    /// 🍳 A recipe, open (59.3).
    @State private var cooking: ListEntry?
    /// It opened by itself because it was just added (61.1).
    @State private var cookingNew = false
    /// Stages (55): swipe further to pick one; the section a drag is over; the Fold
    /// sections that are open; hidden ones peeked at.
    @State private var pickingStage: ListEntry?
    @State private var dropStage: String?
    @State private var openFolds: Set<String> = []
    @State private var showsHidden = false
    @State private var renaming = false
    @State private var pickingIcon = false
    @State private var newName = ""
    @State private var confirmsDelete = false
    @State private var confirmsLeave = false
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
    /// Own-field filter chips (53.5): field id → values picked.
    @State private var pickedValues: [String: Set<String>] = [:]
    @State private var order: ListItems.Order = .usual
    /// "How was it?" (48.6).
    @State private var finishing: ListEntry?
    @State private var editingAddOns = false
    @State private var friendsList = Friends.shared
    @State private var account = Account.shared
    /// "Told Angel 🛒" after Heading to the store.
    @State private var headingNote: String?
    @State private var heading = false
    /// 🖼 Pictures (64): one open big, adding one to a thing, and Rows or Grid.
    @State private var viewingPhoto: PhotoViewing?
    @State private var addingPhoto: ListEntry?
    @State private var grid = false
    /// 🎛 View & filter (66): the sheet, and what grid cards leave off on this phone.
    @State private var showsOptions = false
    @State private var cardHidden: Set<ListOptions.CardPart> = []
    /// 📸 Diary (65): a day's page, today's picture, the daily reminder.
    @State private var diaryPage: DiaryPageTarget?
    @State private var diaryCamera = false
    @State private var remindering = false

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
                                       scales: features.ratings, values: pickedValues)
        let open = shown.filter { !$0.isDone }
        let done = shown.filter(\.isDone)
        let groups = Self.groups(open, byStore: false)
        let filtering = !query.isEmpty || show != .all || !pickedTags.isEmpty || !pickedValues.isEmpty
        let share = store.share(for: list.id)
        // Can see only, and not mine (48.11): look and claim, nothing else.
        let looksOnly = share?.looksOnly == true
        let popsUp = list.popsUpAtStores(mine: share?.isMine ?? true)
        let diary = list.isDiary

        return List {
            Section {
                // Plain text first (51): type, Return, done. Fields show in the box.
                if !looksOnly {
                    if diary {
                        // 📸 No typing box (65.2): today's picture, or today's page.
                        DiaryTopButtons(list: list, hasToday: Diary.days(all, calendar: .current)
                                            .contains(Habits.dayKey(Date(), calendar: .current)),
                                        onCamera: { diaryCamera = true },
                                        onWrite: { diaryPage = DiaryPageTarget(entryId: nil) })
                            .listRowBackground(Color.clear)
                            .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
                    } else {
                    ListQuickAdd(list: list, features: features, me: me) { entry in
                        cookingNew = true
                        cooking = entry
                    }
                        .listRowBackground(Theme.surface)
                    }
                }
            } header: {
                // Always this order: title, who's on it, the stores line (51.6), then add.
                VStack(alignment: .leading, spacing: 6) {
                    titleHeader(list)
                    infoLine(list, share)
                    if popsUp {
                        storesLine(list)
                    }
                    if let note = OfflineChanges.note(for: list.id) {
                        // L3: what the others changed while this phone was offline.
                        Label(OfflineChanges.text(note), systemImage: "arrow.triangle.2.circlepath")
                            .font(.footnote)
                            .foregroundStyle(Theme.secondaryText)
                    }
                }
                .textCase(nil)
            }

            // Groceries with others (48.4): tell them, so they can add things. Never where.
            if let share, share.isGoing, !share.others.isEmpty, popsUp, !looksOnly {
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

            // 💲 What it adds up to (59.2), and the budget only I see.
            if features.showsTotal, !all.isEmpty {
                Section {
                    PriceTotalCard(list: list, entries: all, stages: features.liveStages, showsIdeas: features.forWho)
                        .listRowBackground(Theme.surface)
                }
            }

            // 📸 A diary's count (65.2). Rows / Grid and the filters are in the search bar (66).
            if diary, !all.isEmpty {
                Section {
                    Text(Self.diaryCount(list, all))
                        .font(.subheadline)
                        .foregroundStyle(Theme.secondaryText)
                        .frame(maxWidth: .infinity, alignment: .trailing)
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
                    Text(looksOnly ? "Nothing here yet."
                         : diary ? "Nothing here yet. Add today’s above: each one keeps its day."
                         : "Nothing here yet. Add above, or tell wait. in the chat.")
                        .font(.subheadline)
                        .foregroundStyle(Theme.secondaryText)
                        .listRowBackground(Color.clear)
                }
            }

            if diary {
                DiarySections(entries: shown, grid: features.photos && grid, looksOnly: looksOnly,
                              elsewhere: { elsewhere($0) },
                              onOpen: { diaryPage = DiaryPageTarget(entryId: $0.id) },
                              onPhoto: { entry, order in showPhoto(entry, order: order) },
                              onDelete: { entry in
                                  store.delete(entry)
                                  DiaryNotifications.sync()
                                  Haptics.tap()
                              })
            } else if let stages = features.liveStages {
                // The picked sort as is, so it works inside each stage, even one with done and
                // not-done things in it (a stage changed from Fold to Show).
                stageSections(list, stages: stages, entries: shown, searching: !query.isEmpty, looksOnly: looksOnly)
            } else {
            if grid {
                if !open.isEmpty {
                    Section {
                        photoGrid(open, list: list, stages: nil, looksOnly: looksOnly, order: (open + done).map(\.id))
                            .listRowBackground(Color.clear)
                            .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
                    }
                }
            } else {
            ForEach(groups) { group in
                Section {
                    ForEach(group.entries) { entry in
                        row(entry, showsStore: list.kind != .shopping)
                    }
                } header: {
                    if let title = group.title {
                        Text(title)
                    }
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
                // Gone means gone (51): checked today, gone tomorrow.
                Section {
                    ForEach(done) { entry in
                        row(entry, showsStore: list.kind != .shopping)
                    }
                    if !looksOnly {
                        Button("Clear them now", role: .destructive) {
                            store.clearDone(in: list)
                            Haptics.light()
                        }
                        .font(.subheadline)
                    }
                } header: {
                    Text("Done today · \(done.count)")
                } footer: {
                    Text(share?.isMine ?? true
                         ? "They leave tomorrow. To keep what's done, turn on 📒 Keep what's done in ••• › List settings."
                         : "They leave tomorrow.")
                }
            }
            }

            // Linked: the plans and habits this list goes with.
            if !diary {
                Section {
                    LinkedCard(end: .list(list.id), canChange: !looksOnly)
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets())
                }
            }
        }
        // Search first, like everywhere else on iPhone, and it stays put while you scroll.
        .safeAreaInset(edge: .top, spacing: 0) {
            if !all.isEmpty {
                let active = ListOptions.active(list, order: order, tags: pickedTags, values: pickedValues)
                VStack(alignment: .leading, spacing: 8) {
                    searchBar(list, active: active.count)
                    if !active.isEmpty {
                        activeChips(active)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .background(Theme.background)
            }
        }
        .sheet(isPresented: $showsOptions) {
            ListOptionsSheet(list: list, tags: features.tags ? ListItems.allTags(all) : [],
                             offersGrid: ListOptions.offersGrid(list), shownCount: shown.count,
                             grid: Binding(get: { grid }, set: { grid = $0; ListLayout.setGrid(list.id, $0) }),
                             order: $order, pickedTags: $pickedTags, pickedValues: $pickedValues,
                             hiddenParts: Binding(get: { cardHidden },
                                                  set: { cardHidden = $0; ListOptions.setHiddenParts(list.id, $0) }))
        }
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        // So tapping wait. here knows "eggs" go on this list.
        .onAppear {
            AppRouter.shared.openList = .init(id: list.id, name: list.name)
            ListUse.record(list.id)
            grid = ListLayout.isGrid(list.id) && ListOptions.offersGrid(list)
            cardHidden = ListOptions.hiddenParts(list.id)
        }
        .onDisappear {
            if AppRouter.shared.openList?.id == list.id { AppRouter.shared.openList = nil }
            OfflineChanges.clear(list.id)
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
            if features.place, locationLevel != LocationLevel.off.rawValue {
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
                    // Only the owner changes a list's settings (51.9). On a friend's list:
                    // pin it for me, or leave it. Adding and checking off stay for everyone.
                    let owns = store.share(for: list.id)?.isMine ?? true
                    if owns {
                    Button {
                        newName = list.name
                        renaming = true
                    } label: {
                        Label("Rename", systemImage: "pencil")
                    }
                    Button {
                        pickingIcon = true
                    } label: {
                        Label("Icon", systemImage: "face.smiling")
                    }
                    Button {
                        editingAddOns = true
                    } label: {
                        Label("List settings", systemImage: "slider.horizontal.3")
                    }
                    }
                    // ⏰ Mine alone (65.6), so anyone on a shared diary can set theirs.
                    if list.isDiary, store.share(for: list.id)?.looksOnly != true {
                        Button {
                            remindering = true
                        } label: {
                            Label("Daily reminder", systemImage: "alarm")
                        }
                    }
                    Button {
                        store.setPinned(list, list.pinnedAt == nil)
                    } label: {
                        Label(list.pinnedAt == nil ? "Pin to the top" : "Unpin",
                              systemImage: list.pinnedAt == nil ? "pin" : "pin.slash")
                    }
                    if owns {
                    Button(role: .destructive) {
                        // Mine go right away, with Undo on Lists; shared or linked ones ask first.
                        if store.isShared(list.id) || store.linkedItemCount(of: list) > 0 {
                            confirmsDelete = true
                        } else {
                            let stamp = store.delete(list)
                            ListUse.forget(list.id)
                            DiaryNotifications.sync()
                            Haptics.success()
                            ListUndo.shared.pending = .init(text: "🗑 Deleted \(list.name)", deleted: [list.id: stamp])
                            dismiss()
                        }
                    } label: {
                        Label("Delete list", systemImage: "trash")
                    }
                    } else {
                    Button(role: .destructive) {
                        confirmsLeave = true
                    } label: {
                        Label("Leave this list", systemImage: "rectangle.portrait.and.arrow.right")
                    }
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .confirmationDialog("Leave \(list.name)?", isPresented: $confirmsLeave, titleVisibility: .visible) {
                    Button("Leave", role: .destructive) {
                        if let share = store.share(for: list.id) {
                            Task { try? await friendsList.answer(share, going: false) }
                        }
                        Haptics.tap()
                        dismiss()
                    }
                } message: {
                    Text("It stays on everyone else's phones, and nobody is told. Ask \(store.share(for: list.id)?.inviter?.displayName ?? "them") to add you back anytime.")
                }
                .alert("Delete \(list.name) and everything on it?", isPresented: $confirmsDelete) {
                    Button("Delete list", role: .destructive) {
                        store.delete(list)
                        ListUse.forget(list.id)
                        dismiss()
                    }
                    Button("Cancel", role: .cancel) {}
                } message: {
                    Text(Self.deleteWarning(shared: store.isShared(list.id), linked: store.linkedItemCount(of: list)))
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
            if features.place { await search.fillKinds(in: store) }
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
        .confirmationDialog("Move to…", isPresented: Binding(get: { pickingStage != nil }, set: { if !$0 { pickingStage = nil } }),
                            titleVisibility: .visible, presenting: pickingStage) { entry in
            ForEach(features.liveStages ?? []) { stage in
                Button(stage.look == .hide ? "\(stage.label) (hides it)" : stage.label) {
                    withAnimation { store.setStage(entry, stage) }
                    Haptics.success()
                }
            }
        }
        .sheet(item: $carding) { entry in
            let cardShare = store.share(for: entry.listId)
            ThingCard(entryId: entry.id, me: me, looksOnly: cardShare?.looksOnly == true,
                      name: { person in cardShare.flatMap { name(person, in: $0) } ?? "Someone" },
                      onEdit: {
                          // After the card is gone, so the two sheets don't collide.
                          DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { editing = entry }
                      })
                .environment(store)
                .presentationDetents([.medium, .large])
        }
        .sheet(item: $cooking) { entry in
            let recipeShare = store.share(for: entry.listId)
            RecipeView(entryId: entry.id, looksOnly: recipeShare?.looksOnly == true,
                       me: me, name: { person in recipeShare.map { name(person, in: $0) ?? "Someone" } ?? "You" },
                       justAdded: cookingNew)
                .onDisappear { cookingNew = false }
                .environment(store)
                .presentationDetents([.large])
        }
        .sheet(item: $editing) { entry in
            EntryEditor(entry: entry, showsStore: false,
                        showsPlace: features.place || entry.place != nil || entry.location != nil,
                        isPlaces: Self.loves(features), features: features, me: me,
                        people: (share?.isGoing == true ? share?.others.filter(\.isGoing) : nil) ?? [])
                .environment(store)
                .presentationDetents([.medium, .large])
        }
        .sheet(item: $finishing) { entry in
            HowWasItSheet(entry: entry, scales: features.ratings.filter { $0.style != .votes },
                          shared: store.isShared(list.id), me: me)
                .environment(store)
        }
        .sheet(isPresented: $pickingIcon) {
            ListIconPicker(listId: list.id)
                .environment(store)
                .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $editingAddOns) {
            ListAddOnsView(list: list)
                .environment(store)
        }
        .sheet(item: $diaryPage) { target in
            DiaryPage(listId: list.id, entryId: target.entryId, looksOnly: looksOnly)
                .environment(store)
        }
        .fullScreenCover(isPresented: $diaryCamera) {
            DiaryCaptureView(listId: list.id)
                .environment(store)
        }
        .sheet(isPresented: $remindering) {
            DiaryReminderSheet(list: list)
                .environment(store)
        }
        .sheet(item: $addingPhoto) { entry in
            AddPhotoSheet(entry: entry)
                .environment(store)
        }
        .fullScreenCover(item: $viewingPhoto) { viewing in
            ListPhotoViewer(viewing: viewing, looksOnly: looksOnly, canPlan: features.plan && !list.isDiary,
                            diary: list.isDiary) { entry in
                // After the viewer is gone, so the two don't collide.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { edit(entry) }
            }
            .environment(store)
        }
    }

    // MARK: Pictures (64)

    /// Tap a thing: a recipe opens, a shared thing shows its card, mine opens to edit.
    private func edit(_ entry: ListEntry) {
        let share = store.share(for: entry.listId)
        let shared = share.map { $0.isGoing && !$0.others.isEmpty } ?? false
        if list(of: entry)?.isDiary == true {
            diaryPage = DiaryPageTarget(entryId: entry.id)
        } else if list(of: entry)?.features.recipe == true {
            cooking = entry
        } else if shared {
            carding = entry
        } else if share?.looksOnly != true {
            editing = entry
        }
    }

    /// "🔥 6 days in a row" (65.2) when counting is on, else how many days.
    static func diaryCount(_ list: ItemList, _ entries: [ListEntry]) -> String {
        let streak = Diary.streak(entries, now: Date(), calendar: .current)
        if streak >= 2, DiaryReminder.get(list.id).streak { return "🔥 \(streak) days in a row" }
        let days = Diary.days(entries, calendar: .current).count
        return days == 1 ? "1 day" : "\(days) days"
    }

    /// "on Ale's phone" (64.7): a picture that was saved on someone else's phone.
    private func elsewhere(_ entry: ListEntry) -> String {
        if let share = store.share(for: entry.listId), let by = entry.addedBy, by != me,
           let who = name(by, in: share) {
            return "on \(who)’s phone"
        }
        return "on another phone"
    }

    /// The things with a picture on this phone, in order, for flipping through.
    private func showPhoto(_ entry: ListEntry, order: [String]) {
        let here = order.filter { id in ListPhotos.isHere(store.entries.first { $0.id == id }?.photo) }
        viewingPhoto = PhotoViewing(id: entry.id, order: here)
    }

    /// Tap a picture: open it; the dashed 📷: add one; someone else's: the thing itself.
    private func tapPhoto(_ entry: ListEntry, looksOnly: Bool, order: [String]) {
        if ListPhotos.isHere(entry.photo) {
            showPhoto(entry, order: order)
        } else if entry.photo == nil, !looksOnly {
            addingPhoto = entry
        } else {
            edit(entry)
        }
    }

    /// The picture where the emoji usually goes (64.2).
    private func photoButton(_ entry: ListEntry, looksOnly: Bool) -> some View {
        Button {
            let order = list(of: entry).map { store.entries(in: $0).map(\.id) } ?? [entry.id]
            tapPhoto(entry, looksOnly: looksOnly, order: order)
        } label: {
            ListPhotoThumb(entry: entry, elsewhere: elsewhere(entry))
        }
        .buttonStyle(.borderless)
    }

    /// ▦ Grid (64.3, 66): two across. A picture on top when it has one, else a big card with
    /// a peek at it. On a staged list its stage sits in the corner, tap to move it, and cards
    /// drag between sections like rows. Tap to open; hold for the rest.
    private func photoGrid(_ entries: [ListEntry], list: ItemList, stages: [ListStage]?, looksOnly: Bool,
                           order: [String]) -> some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)],
                  alignment: .leading, spacing: 12) {
            ForEach(entries) { entry in
                let stage = stages.flatMap { ListStages.current(entry, in: $0) }
                let tint: Color = {
                    if let stages, let stage { return ListStages.color(stage, in: stages) }
                    return Theme.primary
                }()
                ListGridCard(entry: entry,
                             showsPicture: !cardHidden.contains(.picture),
                             details: cardHidden.contains(.details) ? nil : detail(entry, showsStore: list.kind != .shopping),
                             preview: cardHidden.contains(.preview) ? nil : ListOptions.preview(entry),
                             tint: tint, elsewhere: elsewhere(entry)) {
                    if let stages {
                        stageMenu(entry, stages: stages, looksOnly: looksOnly)
                    }
                }
                .opacity(stages == nil && entry.isDone ? 0.6 : 1)
                .onTapGesture {
                    if ListPhotos.isHere(entry.photo), !cardHidden.contains(.picture) {
                        showPhoto(entry, order: order)
                    } else {
                        edit(entry)
                    }
                }
                .draggable(entry.id) {
                    Text(entry.text)
                        .font(.body.weight(.semibold))
                        .padding(12)
                        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .contextMenu {
                    if !looksOnly {
                        if stages == nil {
                            Button {
                                store.toggle(entry)
                                Haptics.success()
                            } label: {
                                Label(entry.isDone ? "Uncheck" : "Check off", systemImage: "checkmark.circle")
                            }
                        } else if let verb = Self.againVerb(list) {
                            Button {
                                withAnimation { store.didAgain(entry) }
                                Haptics.success()
                            } label: {
                                Label(verb.button, systemImage: "plus.circle")
                            }
                        }
                        if list.features.photos {
                            Button {
                                addingPhoto = entry
                            } label: {
                                Label(entry.photo == nil ? "Add a picture" : "Change picture", systemImage: "camera")
                            }
                        }
                    }
                    Button {
                        edit(entry)
                    } label: {
                        Label(looksOnly ? "Open" : "Edit", systemImage: "pencil")
                    }
                    if !looksOnly {
                        Button(role: .destructive) {
                            store.delete(entry)
                        } label: {
                            Label("Delete", systemImage: "trash")
                        }
                    }
                }
            }
        }
    }

    /// The circle that checks it off.
    private func checkButton(_ entry: ListEntry) -> some View {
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

    // MARK: Shared (48.4, 48.10, 48.11)

    private func infoParts(_ list: ItemList, _ share: Share?, shared: Bool) -> [String] {
        var parts: [String] = []
        if shared, let share {
            let names = share.others.filter(\.isGoing).map(\.displayName)
            if share.looksOnly {
                parts.append("👀 You can see this · \(share.inviter?.displayName ?? "A friend") shared it with you")
            } else if share.viewOnly == true {
                parts.append("👀 \(Self.names(names)) can see this · only you change it")
            } else {
                parts.append("👥 You & \(Self.names(names))")
            }
        }
        return parts
    }

    /// Under the title: "👥 You & Angel", or "👀 You can see this · Cat shared it with you".
    @ViewBuilder
    private func infoLine(_ list: ItemList, _ share: Share?) -> some View {
        let shared = share.map { $0.isGoing && !$0.others.isEmpty } ?? false
        let parts = infoParts(list, share, shared: shared)
        if !parts.isEmpty {
            Text(parts.joined(separator: " · "))
                .font(.footnote)
                .foregroundStyle(Theme.secondaryText)
                .lineLimit(2)
        }
    }

    /// Before deleting a shared list, or one plans are linked to.
    static func deleteWarning(shared: Bool, linked: Int) -> String {
        let plans = linked == 1 ? "1 plan" : "\(linked) plans"
        switch (shared, linked > 0) {
        case (true, true): return "It's shared: this deletes it for everyone on it. It's linked to \(plans), and they'll lose it."
        case (true, false): return "It's shared: this deletes it for everyone on it."
        default: return "It's linked to \(plans). They'll lose it, but stay as they are."
        }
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
    private func whoLine(_ entry: ListEntry, _ share: Share, claims: Bool) -> String? {
        if entry.isDone {
            guard let who = name(entry.doneBy, in: share) else { return nil }
            let at = (entry.doneAt ?? entry.updatedAt).formatted(date: .omitted, time: .shortened)
            let keeps = list(of: entry)?.keepsDone == true
            return "✓ \(who) \(keeps ? "did this" : "got this") · \(at)"
        }
        let claimed = claims ? store.claims(on: entry) : []
        if let claim = claimed.first(where: { $0.by == me }) ?? claimed.first {
            // On a can-see-only list the others don't see who: "Someone's getting this".
            if claim.by != me && share.looksOnly { return "🙋 Someone's getting this" }
            let who = name(claim.by, in: share) ?? "Someone"
            return who == "You" ? "🙋 You're getting this" : "🙋 \(who)'s getting this"
        }
        // Who added it is the dot at the end of the gray line (54.1).
        return nil
    }

    /// "I'll get it" on things to get, "I'm getting this" on keep lists. Tap again to take it back.
    @ViewBuilder
    private func claimButton(_ entry: ListEntry, _ share: Share) -> some View {
        let mine = store.isClaimedByMe(entry)
        let someoneElse = store.claims(on: entry).contains { $0.by != me }
        if mine || !someoneElse {
            Button {
                store.toggleClaim(entry)
                Haptics.tap()
            } label: {
                Text(mine ? "Got it 🙋" : (share.looksOnly ? "I'm getting this" : "I'll get it"))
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
    private func extras(_ entry: ListEntry, _ features: ListAddOns, ratings: Bool = true) -> some View {
        // On a shared list, ratings are the average on the right instead (54.1).
        let all = ListItems.lines(entry, scales: features.ratings, me: me) { person in
            friendsList.friend(person)?.displayName ?? "Someone"
        }
        let lines = ratings ? all : []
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

    /// At the very top of every list with things on it. At its end (66): Rows / Grid in one
    /// tap, and the sliders for View & filter, filled in with a count while something is on.
    private func searchBar(_ list: ItemList, active: Int) -> some View {
        HStack(spacing: 4) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(Theme.secondaryText)
            TextField("Search \(list.name)", text: $query)
                .autocorrectionDisabled()
                .padding(.leading, 4)
            if !query.isEmpty {
                Button { query = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.secondaryText)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Clear search")
            }
            if ListOptions.offersGrid(list) {
                Button {
                    withAnimation(.snappy) {
                        grid.toggle()
                        ListLayout.setGrid(list.id, grid)
                    }
                    Haptics.tap()
                } label: {
                    Image(systemName: grid ? "list.bullet" : "square.grid.2x2")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(Theme.text)
                        .frame(width: 38, height: 38)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .accessibilityLabel(grid ? "Show as rows" : "Show as grid")
            }
            Button {
                showsOptions = true
                Haptics.tap()
            } label: {
                Image(systemName: "slider.horizontal.3")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(active > 0 ? Theme.onPrimary : Theme.text)
                    .frame(width: 38, height: 38)
                    .background(active > 0 ? Theme.primary : .clear, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(alignment: .topTrailing) {
                        if active > 0 {
                            Text("\(active)")
                                .font(.caption2.weight(.heavy))
                                .foregroundStyle(Theme.primary)
                                .frame(minWidth: 16, minHeight: 16)
                                .background(Theme.onPrimary, in: Circle())
                                .offset(x: 4, y: -4)
                        }
                    }
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(active > 0 ? "View and filter, \(active) on" : "View and filter")
        }
        .padding(.leading, 12)
        .padding(.trailing, 4)
        .padding(.vertical, 3)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .foregroundStyle(Theme.text)
        .font(.body)
    }

    /// While something is on: one slim chip for each, ✕ to take it off (66).
    private func activeChips(_ active: [ListOptions.Active]) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(active) { item in
                    Button {
                        withAnimation(.snappy) { turnOff(item.kind) }
                        Haptics.tap()
                    } label: {
                        HStack(spacing: 5) {
                            Text(item.label)
                            Image(systemName: "xmark")
                                .font(.caption2.weight(.heavy))
                        }
                        .font(.footnote.weight(.bold))
                        .foregroundStyle(Theme.onPrimary)
                        .padding(.leading, 11)
                        .padding(.trailing, 9)
                        .padding(.vertical, 6)
                        .background(Theme.primary, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Turn off \(item.label)")
                }
                if active.count > 1 {
                    Button("Clear") {
                        withAnimation(.snappy) {
                            order = .usual
                            pickedTags = []
                            pickedValues = [:]
                        }
                        Haptics.tap()
                    }
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Theme.secondaryText)
                    .buttonStyle(.plain)
                    .padding(.horizontal, 6)
                }
            }
        }
    }

    private func turnOff(_ kind: ListOptions.Active.Kind) {
        switch kind {
        case .order:
            order = .usual
        case .tag(let tag):
            pickedTags.remove(tag)
        case .value(let field, let value):
            var picked = pickedValues[field] ?? []
            picked.remove(value)
            pickedValues[field] = picked.isEmpty ? nil : picked
        }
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
        // 🙋 only on lists with Who's getting it turned on.
        let claims = list(of: entry)?.features.claims == true
        // 🖼 With pictures (64.2): the picture goes first and the circle moves to the end.
        let photos = list(of: entry)?.features.photos == true
        // 🪜 Staged lists (55.6): the stage is the whole system. No circle, nothing crossed out.
        let stages = list(of: entry)?.features.liveStages
        let crossed = entry.isDone && entry.lovedAt == nil && stages == nil
        return HStack(spacing: 12) {
            if photos {
                photoButton(entry, looksOnly: looksOnly)
            } else if let stages {
                stageMenu(entry, stages: stages, looksOnly: looksOnly)
            } else if !looksOnly {
                checkButton(entry)
            }

            Button {
                if list(of: entry)?.features.recipe == true {
                    cooking = entry
                } else if shared {
                    carding = entry
                } else if !looksOnly {
                    editing = entry
                }
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(ListItems.title(entry, quantity: list(of: entry)?.features.quantity ?? false))
                            .strikethrough(crossed)
                            .foregroundStyle(crossed ? Theme.secondaryText : Theme.text)
                        if entry.lovedAt != nil {
                            Image(systemName: "heart.fill")
                                .font(.caption)
                                .foregroundStyle(Theme.primary)
                                .accessibilityLabel("Loved it")
                        }
                    }
                    if let line = grayLine(entry, showsStore: showsStore, share: shared ? share : nil) {
                        line
                            .font(.caption)
                            .foregroundStyle(Theme.secondaryText)
                            .lineLimit(2)
                    }
                    if let features = list(of: entry)?.features {
                        extras(entry, features, ratings: !shared)
                    }
                    if shared, let share, let who = whoLine(entry, share, claims: claims) {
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
            if shared, let share, let features = list(of: entry)?.features,
               let average = ListItems.average(entry, scales: features.ratings, me: me) {
                // The average and who rated, stacked (54.1): rows never get longer.
                VStack(alignment: .trailing, spacing: 3) {
                    Text(average.text)
                        .font(.caption.weight(.bold))
                    HStack(spacing: 4) {
                        RaterStack(people: average.people, name: { name($0, in: share) ?? "Someone" })
                        Text("\(average.people.count)")
                            .font(.caption2)
                            .foregroundStyle(Theme.secondaryText)
                    }
                }
                .accessibilityElement(children: .combine)
            }
            if let features = list(of: entry)?.features,
               let votes = features.ratings.first(where: { $0.style == .votes }), !looksOnly {
                voteButton(entry, votes, features)
            }
            if shared, claims, !entry.isDone, let share {
                claimButton(entry, share)
            }
            if stages != nil, let verb = Self.againVerb(list(of: entry)), !looksOnly {
                againButton(entry, verb: verb)
            }
            if photos, let stages {
                stageMenu(entry, stages: stages, looksOnly: looksOnly)
            } else if photos, !looksOnly {
                checkButton(entry)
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
        .swipeActions(edge: .leading, allowsFullSwipe: true) {
            // Stages (55.4): a swipe moves it to the next one; Pick for any.
            if let stages = list(of: entry)?.features.liveStages, !looksOnly,
               let now = ListStages.current(entry, in: stages) {
                if let next = ListStages.next(after: now, in: stages) {
                    Button {
                        withAnimation { store.setStage(entry, next) }
                        Haptics.success()
                    } label: {
                        Label("→ \(next.label)", systemImage: "arrow.right")
                    }
                    .tint(ListStages.color(next, in: stages))
                }
                Button {
                    pickingStage = entry
                } label: {
                    Label("Pick", systemImage: "list.bullet")
                }
                .tint(.gray)
            } else if let owner = list(of: entry), Self.loves(owner.features) {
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

    /// One quiet line under the name (51.3): what its fields hold. Whatever was typed
    /// shows, so nothing on it is ever hidden by a list's kind.
    private func detail(_ entry: ListEntry, showsStore: Bool) -> String? {
        let features = list(of: entry)?.features ?? ListAddOns()
        let extras: [String?] = [showsStore ? entry.store.map { "at \($0)" } : nil,
                                 features.forWho ? entry.forWho.map { "for \($0)" } : nil,
                                 features.price ? (entry.price.map { ListPrices.text($0) }
                                                   ?? entry.priceGuess.map { "~\(ListPrices.text($0))" }) : nil,
                                 features.recipe ? Recipes.summary(entry) : nil,
                                 ListItems.whereLine(entry),
                                 ListItems.host(entry.link).map { "🔗 \($0)" }, ListItems.shortNote(entry.note),
                                 Self.timesLine(entry, list: list(of: entry))]
        // My own fields first (53.5): "Susanna Clarke · Kindle".
        let parts = (ListItems.ownLine(entry, fields: features.liveOwn) + extras.compactMap { $0 })
            .filter { !$0.isEmpty }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    // MARK: Stages (55)

    /// The list grouped by stage (55.3, 55.6): Show stages as sections, in the order set in
    /// the stage settings; each Fold stage folded at the bottom; Hide stages off the list, behind a small
    /// "2 hidden" line (searching finds them too). Hold and drag a row into another section
    /// to move it (55.7).
    @ViewBuilder
    private func stageSections(_ list: ItemList, stages: [ListStage], entries: [ListEntry], searching: Bool,
                               looksOnly: Bool) -> some View {
        let layout = ListStages.layout(entries, stages: stages)
        ForEach(layout.shown, id: \.stage.id) { section in
            Section {
                stageEntries(section.entries, list: list, stage: section.stage, stages: stages, looksOnly: looksOnly)
            } header: {
                stageHeader(section.stage, count: section.entries.count, stages: stages, looksOnly: looksOnly)
            }
        }
        // Fold (55.6): the same section as any other, with a fold arrow on its header.
        ForEach(layout.folded, id: \.stage.id) { section in
            let open = openFolds.contains(section.stage.id)
            Section {
                if open {
                    stageEntries(section.entries, list: list, stage: section.stage, stages: stages, looksOnly: looksOnly)
                }
            } header: {
                Button {
                    withAnimation {
                        if open { openFolds.remove(section.stage.id) } else { openFolds.insert(section.stage.id) }
                    }
                    Haptics.tap()
                } label: {
                    HStack(spacing: 8) {
                        stageHeader(section.stage, count: section.entries.count, stages: stages, looksOnly: looksOnly)
                        Image(systemName: "chevron.down")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(Theme.secondaryText)
                            .rotationEffect(.degrees(open ? 0 : -90))
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint(open ? "Folds it" : "Opens it")
            } footer: {
                if !list.keepsDone { Text("They leave tomorrow.") }
            }
        }
        if !layout.hidden.isEmpty {
            if searching || showsHidden {
                ForEach(layout.hidden, id: \.stage.id) { section in
                    Section {
                        stageEntries(section.entries, list: list, stage: section.stage, stages: stages, looksOnly: looksOnly)
                            .opacity(0.75)
                    } header: {
                        stageHeader(section.stage, count: section.entries.count, stages: stages, looksOnly: looksOnly)
                    }
                }
            }
            if !searching {
                Section {
                    Button {
                        withAnimation { showsHidden.toggle() }
                        Haptics.tap()
                    } label: {
                        Label(showsHidden ? "Hide them again" : ListStages.hiddenLine(layout),
                              systemImage: showsHidden ? "eye.slash" : "eye")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(Theme.secondaryText)
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.plain)
                    .listRowBackground(Color.clear)
                } footer: {
                    if !list.keepsDone { Text("Hidden things leave tomorrow.") }
                }
            }
        }
    }

    /// The colored dot and "🍳 Made it · 3".
    private func stageTitle(_ stage: ListStage, count: Int, stages: [ListStage]) -> some View {
        HStack(spacing: 6) {
            Circle()
                .fill(ListStages.color(stage, in: stages))
                .frame(width: 9, height: 9)
            Text("\(stage.label) · \(count)")
                .foregroundStyle(Theme.text)
        }
        .accessibilityElement(children: .combine)
    }

    /// The circle's place on a staged list: its stage's emoji (or color), tap to move it.
    private func stageMenu(_ entry: ListEntry, stages: [ListStage], looksOnly: Bool) -> some View {
        let now = ListStages.current(entry, in: stages)
        let color = now.map { ListStages.color($0, in: stages) } ?? Theme.secondaryText
        let face = ZStack {
            Circle()
                .fill(color.opacity(0.22))
            Circle()
                .strokeBorder(color, lineWidth: 1.5)
            if let emoji = now?.emoji {
                Text(emoji).font(.system(size: 15))
            } else {
                Circle().fill(color).frame(width: 9, height: 9)
            }
        }
        .frame(width: 30, height: 30)
        return Group {
            if looksOnly {
                face.accessibilityLabel(now?.label ?? "")
            } else {
                Menu {
                    ForEach(stages) { stage in
                        Button {
                            withAnimation { store.setStage(entry, stage) }
                            Haptics.success()
                            askHowItWas(entry, from: now, to: stage, stages: stages)
                        } label: {
                            if stage.id == now?.id {
                                Label(stage.label, systemImage: "checkmark")
                            } else {
                                Text(stage.look == .hide ? "\(stage.label) (hides it)" : stage.label)
                            }
                        }
                    }
                } label: {
                    face
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Stage: \(now?.label ?? ""). Tap to move it")
            }
        }
    }

    /// "How was it?" (48.6) the first time something moves on from the first stage, on a
    /// list that keeps what's done and has ratings.
    private func askHowItWas(_ entry: ListEntry, from: ListStage?, to stage: ListStage, stages: [ListStage]) {
        guard let owner = list(of: entry), owner.keepsDone, from?.id == stages.first?.id, stage.id != from?.id,
              stage.look != .hide, owner.features.ratings.contains(where: { $0.style != .votes }),
              ListItems.mine(entry.ratings, me: me).isEmpty else { return }
        finishing = entry
    }

    /// "+1" (55.8): done once more. On recipes and places only.
    private func againButton(_ entry: ListEntry, verb: (button: String, line: String)) -> some View {
        Button {
            withAnimation { store.didAgain(entry) }
            Haptics.success()
        } label: {
            Text("+1")
                .font(.caption.weight(.heavy))
                .foregroundStyle(Theme.text)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Theme.primarySoft, in: Capsule())
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(verb.button)
    }

    /// The +1's words: "Cooked it again" / "Made 3×" for recipes, "Went again" / "Been 3×" for places.
    static func againVerb(_ list: ItemList?) -> (button: String, line: String)? {
        guard let list, list.features.liveStages != nil else { return nil }
        if list.features.recipe { return ("Cooked it again", "Made") }
        if list.kind == .places || list.features.place { return ("Went again", "Been") }
        return nil
    }

    /// "Made 3× · last Dec 20", in the gray line.
    static func timesLine(_ entry: ListEntry, list: ItemList?, now: Date = Date()) -> String? {
        guard let times = entry.timesDone, times > 0, let verb = againVerb(list) else { return nil }
        var line = "\(verb.line) \(times)×"
        if let last = entry.lastDoneAt {
            let day = Calendar.current.isDate(last, inSameDayAs: now) ? "today"
                : last.formatted(.dateTime.month(.abbreviated).day())
            line += " · last \(day)"
        }
        return line
    }

    /// A stage's things as rows, or as cards in the grid (66).
    @ViewBuilder
    private func stageEntries(_ entries: [ListEntry], list: ItemList, stage: ListStage, stages: [ListStage],
                              looksOnly: Bool) -> some View {
        if grid {
            photoGrid(entries, list: list, stages: stages, looksOnly: looksOnly, order: entries.map(\.id))
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
        } else {
            ForEach(entries) { entry in
                stageRow(entry, list: list, stage: stage, looksOnly: looksOnly)
            }
        }
    }

    private func stageRow(_ entry: ListEntry, list: ItemList, stage: ListStage, looksOnly: Bool) -> some View {
        row(entry, showsStore: list.kind != .shopping)
            .draggable(entry.id) {
                Text(entry.text)
                    .font(.body.weight(.semibold))
                    .padding(12)
                    .background(Theme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            .dropDestination(for: String.self) { ids, _ in
                !looksOnly && move(ids, to: stage)
            }
    }

    private func stageHeader(_ stage: ListStage, count: Int, stages: [ListStage], looksOnly: Bool) -> some View {
        let over = dropStage == stage.id
        return stageTitle(stage, count: count, stages: stages)
            .font(.subheadline.weight(.bold))
            .textCase(nil)
            .frame(maxWidth: .infinity, minHeight: 28, alignment: .leading)
            .contentShape(Rectangle())
            .background(over ? Theme.primarySoft.opacity(0.6) : .clear, in: RoundedRectangle(cornerRadius: 8))
            .dropDestination(for: String.self) { ids, _ in
                !looksOnly && move(ids, to: stage)
            } isTargeted: { on in
                if on { dropStage = stage.id } else if dropStage == stage.id { dropStage = nil }
            }
    }

    private func move(_ ids: [String], to stage: ListStage) -> Bool {
        let moving = store.entries.filter { ids.contains($0.id) }
        guard !moving.isEmpty else { return false }
        withAnimation {
            for entry in moving { store.setStage(entry, stage) }
        }
        dropStage = nil
        Haptics.success()
        return true
    }

    /// The quiet line, and on a shared list: "💬 3 · ● Maya" (54.1). Who added it is a
    /// small dot and name at the end, like a shared playlist.
    private func grayLine(_ entry: ListEntry, showsStore: Bool, share: Share?) -> Text? {
        var parts: [String] = []
        if let detail = detail(entry, showsStore: showsStore) { parts.append(detail) }
        guard let share else { return parts.isEmpty ? nil : Text(parts.joined(separator: " · ")) }
        let said = list(of: entry)?.features.commentsOn == true ? store.comments(on: entry).count : 0
        if said > 0 { parts.append("💬 \(said)") }
        guard let by = entry.addedBy, let who = name(by, in: share) else {
            return parts.isEmpty ? nil : Text(parts.joined(separator: " · "))
        }
        let lead = parts.isEmpty ? "" : parts.joined(separator: " · ") + " · "
        let dot = Text(Image(systemName: "circle.fill")).font(.system(size: 7))
            .foregroundColor(Color(uiColor: FriendFace.color(for: by)))
        return Text(lead) + dot + Text(" " + (who == "You" ? "you" : who))
    }

    /// "♥ Loved it" (swipe right): lists of places with no ratings, where a heart is the rating.
    static func loves(_ features: ListAddOns) -> Bool {
        features.place && !features.hasRatings
    }

    private func list(of entry: ListEntry) -> ItemList? {
        store.lists.first { $0.id == entry.listId }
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
    @State private var ownValues: [String: String]
    @State private var stage: ListStage?
    @State private var planning: AddStart?
    @State private var forAccount: String?
    @State private var price: String
    @State private var minutes: Int
    @State private var serves: Int
    /// 🖼 Its picture (64): a new one to save, or the old one taken off, on Save.
    @State private var newPhoto: UIImage?
    @State private var photoRemoved = false
    @State private var pickingPhoto = false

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
        _price = State(initialValue: entry.price.map { ListPrices.text($0) } ?? "")
        _minutes = State(initialValue: entry.minutes ?? 0)
        _serves = State(initialValue: entry.serves ?? 0)
        _link = State(initialValue: entry.link ?? "")
        _quantity = State(initialValue: entry.quantity ?? 1)
        _tagText = State(initialValue: (entry.tags ?? []).joined(separator: ", "))
        _forWho = State(initialValue: entry.forWho ?? "")
        _myRatings = State(initialValue: ListItems.mine(entry.ratings, me: me))
        _ownValues = State(initialValue: entry.fieldValues ?? [:])
        _stage = State(initialValue: features.liveStages.flatMap { ListStages.current(entry, in: $0) })
        _loved = State(initialValue: entry.lovedAt != nil)
        _text = State(initialValue: entry.text)
        _place = State(initialValue: entry.store ?? "")
        _note = State(initialValue: entry.note ?? "")
        _whereText = State(initialValue: entry.place?.label ?? entry.location ?? "")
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
                        Text(brand: "Places you loved come first when wait. suggests somewhere to go. Notes like \"great brunch\" help too.")
                    }
                }
                if let stages = features.liveStages {
                    Section {
                        StagePicker(stages: stages, picked: stage) { stage = $0 }
                    } header: {
                        Text("🪜 Stage")
                    }
                }
                if !features.liveOwn.isEmpty {
                    Section {
                        ForEach(features.liveOwn) { field in
                            OwnFieldInput(field: field, value: Binding(
                                get: { ownValues[field.id] ?? "" },
                                set: { ownValues[field.id] = $0 }), boxed: false)
                        }
                    }
                }
                if features.photos || entry.photo != nil {
                    pictureSection
                }
                addOnFields
                if showsPlace {
                    Section {
                        PlaceField(prompt: "Type it, or find it on the map", text: $whereText, place: $spot)
                        if let spot {
                            PlaceMapPreview(place: spot, height: 140)
                                .listRowInsets(EdgeInsets())
                        }
                    } header: {
                        Text("📍 Place")
                    } footer: {
                        Text("Type anything, like “the truck behind Shell”. Or pick it on the map, and plans there get directions.")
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
                        // Typed in my own words, not from the map (51.4): kept as it is.
                        if showsPlace {
                            changed.location = spot == nil ? ItemStore.nonEmpty(whereText) : nil
                        }
                        if features.link || entry.link != nil { changed.link = link }
                        if features.quantity { changed.quantity = quantity }
                        if features.recipe {
                            changed.minutes = minutes > 0 ? minutes : nil
                            changed.serves = serves > 0 ? serves : nil
                        }
                        if features.price || entry.price != nil {
                            changed.price = ListPrices.parse(price)
                            // A real price replaces the guess (59.5).
                            if changed.price != nil { changed.priceGuess = nil }
                        }
                        // Removed fields keep their values (53.6).
                        changed.fieldValues = ListItems.merged(entry.fieldValues, ownValues, fields: features.liveOwn)
                        if features.tags { changed.tags = ListItems.tags(from: tagText) }
                        if features.forWho {
                            changed.forWho = forWho
                            changed.forAccount = forAccount
                        }
                        // My ratings go in after: on a shared list, as my own row (54).
                        var rated: [String: Int]?
                        if !features.ratings.isEmpty {
                            var mine = ListItems.mine(entry.ratings, me: me)
                            for scale in features.ratings where scale.style != .votes {
                                mine[scale.id] = myRatings[scale.id].flatMap { $0 > 0 ? $0 : nil }
                            }
                            if mine != ListItems.mine(entry.ratings, me: me) { rated = mine }
                        }
                        if isPlaces, loved != (entry.lovedAt != nil) {
                            changed.lovedAt = loved ? (entry.lovedAt ?? Date()) : nil
                            if loved {
                                changed.isDone = true
                                changed.doneAt = entry.doneAt ?? Date()
                            }
                        }
                        guard !changed.text.isEmpty else { return }
                        if let newPhoto, let id = ListPhotos.save(newPhoto) {
                            ListPhotos.remove(entry.photo)
                            changed.photo = id
                        } else if photoRemoved {
                            ListPhotos.remove(entry.photo)
                            changed.photo = nil
                        }
                        store.update(changed)
                        if let rated { store.setMyRatings(changed, rated) }
                        if let stage, stage != features.liveStages.flatMap({ ListStages.current(entry, in: $0) }) {
                            store.setStage(changed, stage)
                        }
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

    /// 🖼 Picture (64.4): take, pick or paste; saved on this phone when I tap Save.
    private var pictureSection: some View {
        Section {
            let shown: UIImage? = newPhoto ?? (photoRemoved ? nil : ListPhotos.image(entry.photo))
            if let shown {
                HStack {
                    Spacer()
                    Image(uiImage: shown)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 200, height: 230)
                        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                        .overlay(alignment: .topTrailing) {
                            Button {
                                newPhoto = nil
                                photoRemoved = true
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.title2)
                                    .symbolRenderingMode(.palette)
                                    .foregroundStyle(.white, .black.opacity(0.55))
                            }
                            .buttonStyle(.borderless)
                            .padding(8)
                            .accessibilityLabel("Remove picture")
                        }
                    Spacer()
                }
            } else if entry.photo != nil, !photoRemoved {
                Text("The picture is saved on another phone. Add your own to see one here.")
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondaryText)
            }
            PhotoSourceButtons(busy: $pickingPhoto) { image in
                newPhoto = image
                photoRemoved = false
            }
            .listRowSeparator(.hidden)
        } header: {
            Text("🖼 Picture")
        } footer: {
            PhotoLockLine()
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
        let showsLink = features.link || entry.link != nil
        if features.recipe {
            Section {
                Stepper(value: $minutes, in: 0...(24 * 60), step: minutes < 60 ? 5 : 15) {
                    Text(minutes > 0 ? "⏱ \(Recipes.time(minutes))" : "⏱ How long: not set")
                }
                Stepper(value: $serves, in: 0...50) {
                    Text(serves > 0 ? "🍽 Serves \(serves)" : "🍽 Serves: not set")
                }
            } header: {
                Text("🍳 Recipe")
            } footer: {
                Text("Ingredients and steps are on the recipe itself: tap it on the list.")
            }
        }
        if features.price || entry.price != nil {
            Section {
                HStack {
                    Text("💲 Price")
                    TextField(entry.priceGuess.map { "about \(ListPrices.text($0))" } ?? "None", text: $price)
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing)
                }
            }
        }
        if showsLink || features.quantity || features.tags || features.forWho {
            Section {
                if showsLink {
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
                        Button(scale.text(n)) { value = value == n ? 0 : n }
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
                            Text(scale.icon ?? "⭐")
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

/// 59.2: "$185 of $300", a bar, and on a gift list "Still just ideas for: Mom, Leo".
/// The budget is mine alone (ListBudget): never synced, never shown to people it's shared with.
struct PriceTotalCard: View {
    let list: ItemList
    let entries: [ListEntry]
    let stages: [ListStage]?
    let showsIdeas: Bool

    @Environment(ItemStore.self) private var store
    @AppStorage(AIConsent.key) private var aiOn = false
    @State private var guessing = false
    @State private var note: String?
    @State private var hitLimit = false
    @State private var showsPlus = false

    var body: some View {
        let total = ListPrices.total(entries, keepsDone: list.keepsDone)
        let toAsk = ListEstimate.toAsk(entries, keepsDone: list.keepsDone)
        let budget = ListBudget.cents(for: list.id)
        let ideas = showsIdeas ? stages.map { ListPrices.stillIdeas(entries, stages: $0) } ?? [] : []
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text((total.guessed > 0 ? "About " : "") + ListPrices.text(total.all))
                    .font(.title3.weight(.heavy))
                if let budget {
                    Text("of \(ListPrices.text(budget))")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.secondaryText)
                }
                Spacer()
                if budget != nil {
                    Text("🔒 only you see the budget")
                        .font(.caption)
                        .foregroundStyle(Theme.secondaryText)
                }
            }
            if let budget {
                ProgressView(value: min(Double(total.all), Double(budget)), total: Double(budget))
                    .tint(total.all > budget ? Theme.error : Theme.primary)
            }
            if total.guessed > 0 {
                Text("\(ListPrices.text(total.typed)) you typed + about \(ListPrices.text(total.guessed)) guessed")
                    .font(.caption).foregroundStyle(Theme.secondaryText)
            } else if total.priced == 0 {
                Text("Open a thing to type its price.")
                    .font(.caption).foregroundStyle(Theme.secondaryText)
            }
            if !ideas.isEmpty {
                Text("Still just ideas for: \(ideas.joined(separator: ", "))")
                    .font(.caption).foregroundStyle(Theme.secondaryText)
            }
            // ✨ Only with AI on, and only when tapped (59.5). Off: no button, typed prices only.
            if aiOn, !toAsk.isEmpty, store.share(for: list.id)?.looksOnly != true {
                Button {
                    estimate(toAsk)
                } label: {
                    Text(guessing ? "Guessing…" : "✨ Estimate the rest (\(toAsk.count))")
                        .font(.subheadline.weight(.bold))
                }
                .buttonStyle(.borderless)
                .disabled(guessing)
                Text("Sends only their names. Guesses show gray with a ~; type a price to replace one.")
                    .font(.caption2).foregroundStyle(Theme.secondaryText)
            }
            if let note {
                Text(note).font(.caption).foregroundStyle(Theme.secondaryText)
                // A limit on Free offers the upgrade (M4).
                if hitLimit && !Membership.shared.hasPlus {
                    Button { showsPlus = true } label: { Text(brand: "See wait. Plus") }
                        .font(.caption.weight(.semibold))
                        .buttonStyle(.borderless)
                }
            }
        }
        .padding(.vertical, 4)
        .sheet(isPresented: $showsPlus) { PlusView() }
    }

    private func estimate(_ asked: [ListEntry]) {
        guessing = true
        note = nil
        hitLimit = false
        Task {
            let result = await ListEstimate.fetch(asked)
            guessing = false
            switch result {
            case .success(let guesses):
                let changed = ListEstimate.apply(guesses, to: asked)
                for entry in changed { store.update(entry) }
                note = changed.isEmpty ? "Couldn't guess those. Type a price instead." : nil
                Haptics.success()
            case .failure(.limit):
                note = "That's all the AI for today. Try again tomorrow."
                hitLimit = true
            case .failure(.offline): note = "Can't reach wait. right now. Try again in a bit."
            case .failure(.failed): note = "Couldn't guess right now. Try again in a bit."
            }
        }
    }
}
