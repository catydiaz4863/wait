import SwiftUI

/// The Lists tab: groceries, restaurants to try, packing… plus templates to start one.
struct ListsView: View {
    @Environment(ItemStore.self) private var store
    @State private var path: [String] = []
    @State private var naming = false
    @State private var newName = ""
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

    private var sort: ListsHome.Sort { ListsHome.Sort(rawValue: sortRaw) ?? .mostUsed }
    private var first: ListsHome.First { ListsHome.First(rawValue: firstRaw) ?? .shared }
    private var folded: Set<String> { Set(foldedRaw.split(separator: ",").map(String.init)) }
    private var order: [String] { orderRaw.split(separator: ",").map(String.init) }

    var body: some View {
        NavigationStack(path: $path) {
            List {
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

                if query.isEmpty {
                    Section {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 10)], spacing: 10) {
                            ForEach(ListTemplate.all) { template in
                                TemplateTile(title: template.name, icon: template.icon) { start(template) }
                            }
                            TemplateTile(title: "Custom", icon: "plus") {
                                newName = ""
                                naming = true
                            }
                        }
                        .padding(.vertical, 4)
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
                    } header: {
                        SectionTitle("Start a list")
                    }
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
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        newName = ""
                        naming = true
                    } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel("New list")
                }
            }
            .alert("New list", isPresented: $naming) {
                TextField("Name", text: $newName)
                Button("Create") {
                    let name = newName.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !name.isEmpty else { return }
                    let list = store.createList(name: name)
                    path.append(list.id)
                }
                Button("Cancel", role: .cancel) {}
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
                Text("Lists hold the stuff that isn't on your schedule: groceries, places to try, packing, gift ideas. Tell wait. \u{201C}need eggs\u{201D} or \u{201C}I want to try that ramen place\u{201D} and it files it for you.")
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondaryText)
                    .listRowBackground(Theme.surface)
            }
        } else {
            Section {
                EmptyView()
            } footer: {
                Text("Hold a list to pin it. ✅ gone when done · 📒 keep when done.")
            }
        }
    }

    private func listLink(_ list: ItemList) -> some View {
        let mine = store.entries.filter { $0.listId == list.id }
        let open = mine.filter { !$0.isDone }.count
        return NavigationLink(value: list.id) {
            ListRow(list: list, subtitle: ListsHome.subtitle(list, open: open, done: mine.count - open),
                    shared: store.isShared(list.id))
        }
        .listRowBackground(Theme.surface)
        .contextMenu {
            Button {
                store.setPinned(list, list.pinnedAt == nil)
                Haptics.tap()
            } label: {
                Label(list.pinnedAt == nil ? "Pin to the top" : "Unpin", systemImage: list.pinnedAt == nil ? "pin" : "pin.slash")
            }
        }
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
                        SearchHit(title: entry.text, detail: hitDetail(entry, in: group.list))
                    }
                    .listRowBackground(Theme.surface)
                }
            } header: {
                Text("\(group.list.type.emoji) \(group.list.name.uppercased())")
                    .font(.caption.weight(.bold))
                    .lineLimit(1)
            }
        }
    }

    private func hitDetail(_ entry: ListEntry, in list: ItemList) -> String {
        let state: String
        if entry.isDone {
            let day = (entry.doneAt ?? entry.updatedAt).formatted(.dateTime.month(.abbreviated).day())
            state = list.keepsDone ? "Done \(day)" : "Checked \(day)"
        } else {
            state = list.keepsDone ? "Want to" : "To get"
        }
        return [state, entry.note].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
    }

    /// Opens the template's list, making it first if I don't have one by that name.
    private func start(_ template: ListTemplate) {
        Haptics.tap()
        if let existing = store.lists.first(where: { $0.name.localizedCaseInsensitiveCompare(template.name) == .orderedSame }) {
            path.append(existing.id)
        } else {
            let list = store.createList(name: template.name, kind: template.kind, icon: template.icon)
            path.append(list.id)
        }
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

/// A list in the overview: icon, name, how much is left, its type and 📌 (48.1).
private struct ListRow: View {
    let list: ItemList
    let subtitle: String
    let shared: Bool

    var body: some View {
        HStack(spacing: 14) {
            ListIcon(symbol: list.symbol)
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
            Text(list.type.emoji)
                .font(.caption)
                .accessibilityLabel(list.type.title)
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

/// The rounded icon tile lists use.
struct ListIcon: View {
    let symbol: String
    var size: CGFloat = 44

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.42, weight: .semibold))
            .foregroundStyle(Theme.onComplementary)
            .frame(width: size, height: size)
            .background(Theme.complementarySoft, in: RoundedRectangle(cornerRadius: size * 0.27, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: size * 0.27, style: .continuous).strokeBorder(Theme.outline))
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
