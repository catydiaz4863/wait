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
        let open = all.filter { !$0.isDone }
        let done = all.filter(\.isDone)
        let groups = Self.groups(open, byStore: false)

        return List {
            Section {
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

            if list.kind == .shopping {
                Section {
                    Button { editingStores = true } label: { storesRow(list) }
                        .buttonStyle(.plain)
                        .listRowBackground(Theme.surface)
                }
            }

            if open.isEmpty && done.isEmpty {
                Section {
                    Text("Nothing here yet. Add above, or tell wait. in the chat.")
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
                    }
                }
            }

            if !done.isEmpty {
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
        .onAppear { AppRouter.shared.openList = .init(id: list.id, name: list.name) }
        .onDisappear {
            if AppRouter.shared.openList?.id == list.id { AppRouter.shared.openList = nil }
        }
        .navigationTitle(list.name)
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
                    Button {
                        newName = list.name
                        renaming = true
                    } label: {
                        Label("Rename", systemImage: "pencil")
                    }
                    Button(role: .destructive) {
                        confirmsDelete = true
                    } label: {
                        Label("Delete list", systemImage: "trash")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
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
        .confirmationDialog("Delete \(list.name) and everything on it?", isPresented: $confirmsDelete, titleVisibility: .visible) {
            Button("Delete list", role: .destructive) {
                store.delete(list)
                dismiss()
            }
        } message: {
            if store.isShared(list.id) {
                Text("It's shared: this deletes it for everyone on it.")
            }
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
            EntryEditor(entry: entry, showsStore: false, showsPlace: list.kind != .shopping,
                        isPlaces: list.kind == .places)
                .environment(store)
                .presentationDetents([.medium])
        }
    }

    /// "🛒 Fresh-Mart · Costco" or "Add the stores you shop at".
    private func storesRow(_ list: ItemList) -> some View {
        let stores = list.stores ?? []
        return HStack(spacing: 12) {
            Image(systemName: "storefront")
                .foregroundStyle(Theme.primary)
            VStack(alignment: .leading, spacing: 2) {
                Text(stores.isEmpty ? "Where do you shop for this?" : stores.joined(separator: " · "))
                    .foregroundStyle(Theme.text)
                    .lineLimit(2)
                Text(stores.isEmpty ? "Add stores, and wait. shows this list when you're at one."
                                    : "At any of these, wait. shows you this list.")
                    .font(.caption)
                    .foregroundStyle(Theme.secondaryText)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Theme.secondaryText)
        }
        .contentShape(Rectangle())
    }

    private func row(_ entry: ListEntry, showsStore: Bool) -> some View {
        HStack(spacing: 12) {
            Button {
                store.toggle(entry)
                if !entry.isDone { Haptics.success() } else { Haptics.tap() }
            } label: {
                Image(systemName: entry.isDone ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(entry.isDone ? Theme.primary : Theme.secondaryText)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(entry.isDone ? "Uncheck" : "Check off")

            Button {
                editing = entry
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(entry.text)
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
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .listRowBackground(Theme.surface)
        .swipeActions(edge: .trailing) {
            Button(role: .destructive) {
                store.delete(entry)
            } label: {
                Label("Delete", systemImage: "trash")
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
        let kind = entry.place?.category.flatMap { $0.isEmpty ? nil : $0.capitalized }
        let parts = [showsStore ? entry.store.map { "at \($0)" } : nil,
                     isShopping ? nil : kind, isShopping ? nil : entry.place?.address, entry.note]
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
        entry.place = place
        store.update(entry)
        newText = ""
        adding = true
        Haptics.tap()
    }

    private func add(to list: ItemList) {
        guard store.addEntry(newText, to: list) != nil else { return }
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

    @Environment(ItemStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var text: String
    @State private var place: String
    @State private var note: String
    @State private var whereText: String
    @State private var spot: Place?
    @State private var loved: Bool

    init(entry: ListEntry, showsStore: Bool, showsPlace: Bool, isPlaces: Bool = false) {
        self.entry = entry
        self.showsStore = showsStore
        self.showsPlace = showsPlace
        self.isPlaces = isPlaces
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
    }
}
