import SwiftUI

/// What a Linked row opens.
private enum LinkedOpen: Identifiable {
    case item(Item)
    case chat(ChatLink)

    var id: String {
        switch self {
        case .item(let item): return "item-\(item.id)"
        case .chat(let link): return link.id
        }
    }
}

/// Linked: everything that goes with this thing, and + Link to add more. The same card on
/// plans, to-dos, lists and habits. Tapping a row opens it; holding one can take it off
/// (only the link goes, never the thing). See Logic/Links.swift.
struct LinkedCard: View {
    let end: ThingLink.End
    /// Look-only things (a list I can only see) show their links but can't change them.
    var canChange = true

    @Environment(ItemStore.self) private var store
    @State private var picking = false
    @State private var showsAll = false
    @State private var opening: LinkedOpen?

    private var things: [Links.Thing] { store.linked(to: end) }
    private var hasPlanned: Bool {
        guard end.kind == .list, let list = store.lists.first(where: { $0.id == end.id }) else { return false }
        return !store.plannedEntries(of: list).isEmpty
    }
    private var item: Item? {
        guard end.kind == .item else { return nil }
        return store.items.first { $0.id == end.id }
    }

    var body: some View {
        let things = self.things
        let shown = showsAll ? things : Array(things.prefix(Links.shownLimit))
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Linked")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.secondaryText)
                Spacer()
                if canChange {
                    Button {
                        picking = true
                    } label: {
                        Label("Link", systemImage: "plus")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Theme.primary)
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("Link something")
                }
            }
            if things.isEmpty && !hasPlanned {
                Text(emptyText)
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let item {
                LinkedNotices(item: item)
            }
            ForEach(shown) { thing in
                row(thing)
            }
            if end.kind == .list {
                plannedRows
            }
            if things.count > Links.shownLimit {
                Button(showsAll ? "Show less" : "See all \(things.count)") {
                    withAnimation { showsAll.toggle() }
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.primary)
                .buttonStyle(.borderless)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .sheet(isPresented: $picking) {
            LinkPickerSheet(screen: end)
                .environment(store)
        }
        .sheet(item: $opening) { open in
            switch open {
            case .item(let item):
                ItemEditorView(target: .edit(item))
                    .environment(store)
            case .chat(let link):
                ChatLinkSheet(link: link) { opening = nil }
                    .environment(store)
            }
        }
    }

    /// On a list: its things that plans picked, each opening the plan.
    @ViewBuilder
    private var plannedRows: some View {
        let planned = store.lists.first { $0.id == end.id }.map { store.plannedEntries(of: $0) } ?? []
        ForEach(planned) { pair in
            ForEach(pair.items) { item in
                Button {
                    opening = .item(item)
                } label: {
                    HStack(spacing: 12) {
                        LinkedIcon(thing: .item(item))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.title).foregroundStyle(Theme.text).lineLimit(2)
                            Text("Picked \(pair.entry.text) · " + Links.detail(.item(item), entries: store.entries,
                                                                            now: Date(), calendar: .current))
                                .font(.footnote)
                                .foregroundStyle(Theme.secondaryText)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(Theme.secondaryText)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var emptyText: String {
        switch end.kind {
        case .item: return "To-dos, lists, a habit: anything that goes with this."
        case .list: return "Plans and habits this list goes with."
        case .entry: return "Plans that picked this one."
        case .habit: return "Plans and lists that go with this habit."
        }
    }

    private func row(_ thing: Links.Thing) -> some View {
        Button {
            open(thing)
        } label: {
            HStack(spacing: 12) {
                LinkedIcon(thing: thing)
                VStack(alignment: .leading, spacing: 2) {
                    Text(thing.title)
                        .foregroundStyle(isFinished(thing) ? Theme.secondaryText : Theme.text)
                        .strikethrough(isFinished(thing))
                        .lineLimit(2)
                    Text(Links.detail(thing, entries: store.entries, now: Date(), calendar: .current))
                        .font(.footnote)
                        .foregroundStyle(Theme.secondaryText)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Theme.secondaryText)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            if canChange {
                Button(role: .destructive) {
                    store.unlink(end, thing.end)
                    Haptics.light()
                } label: {
                    Label("Remove from here", systemImage: "minus.circle")
                }
            }
        }
    }

    private func isFinished(_ thing: Links.Thing) -> Bool {
        if case .item(let item) = thing { return item.status == .done || item.status == .dropped }
        return false
    }

    private func open(_ thing: Links.Thing) {
        switch thing {
        case .item(let item): opening = .item(item)
        case .list(let list): opening = .chat(.list(list.id))
        case .entry(let entry, _): opening = .chat(.list(entry.listId))
        case .habit(let habit): opening = .chat(.habit(habit.id))
        }
    }
}

/// The small picture by a linked thing: its list's icon, its habit's emoji, a circle or a calendar.
struct LinkedIcon: View {
    let thing: Links.Thing

    var body: some View {
        Group {
            switch thing {
            case .item(let item):
                symbol(item.status == .done ? "checkmark.circle.fill" : item.kind == .plan ? "calendar" : "circle")
            case .list(let list):
                ListIcon(list: list, size: 32)
            case .entry(let entry, _):
                symbol(entry.place != nil || entry.location != nil ? "mappin" : "list.bullet")
            case .habit(let habit):
                Text(habit.emoji)
                    .font(.system(size: 17))
                    .frame(width: 32, height: 32)
                    .background(Theme.surfaceSecondary, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            }
        }
        .frame(width: 32, height: 32)
    }

    private func symbol(_ name: String) -> some View {
        Image(systemName: name)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Theme.primary)
            .frame(width: 32, height: 32)
            .background(Theme.surfaceSecondary, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
    }
}

/// The asks a plan's links can need: to-dos that now land after it, and ones left open
/// once it's done or dropped. A to-do sees when it's after the plan it's for.
private struct LinkedNotices: View {
    let item: Item

    @Environment(ItemStore.self) private var store

    var body: some View {
        let calendar = Calendar.current
        let children = store.linkedTodos(of: item)
        let leftOpen = Links.leftOpen(item, children: children)
        let after = Links.isOpen(item) ? Links.openAfter(item, children: children, calendar: calendar) : []
        let parent = store.plan(for: item)
        VStack(alignment: .leading, spacing: 8) {
            if !leftOpen.isEmpty {
                notice(leftOpen.count == 1 ? "1 thing didn't get done." : "\(leftOpen.count) things didn't get done.") {
                    Button("Drop them") {
                        for todo in leftOpen { store.drop(todo) }
                        Haptics.success()
                    }
                    Button("Keep as to-dos") {
                        for todo in leftOpen { store.unlink(.item(todo.id), .item(item.id)) }
                        Haptics.light()
                    }
                }
            } else if !after.isEmpty {
                notice(after.count == 1 ? "1 to-do is after this now." : "\(after.count) to-dos are after this now.") {
                    Button("Move them before") {
                        store.moveBefore(after, plan: item)
                        Haptics.success()
                    }
                }
            }
            if let parent, Links.isOpen(item), Links.isOpen(parent),
               Links.landsAfter(item, plan: parent, calendar: calendar) {
                notice("That's after \(parent.title).") {
                    Button("Move it before") {
                        store.moveBefore([item], plan: parent)
                        Haptics.success()
                    }
                    Button("Keep the date") {
                        store.unlink(.item(item.id), .item(parent.id))
                        Haptics.light()
                    }
                }
            }
        }
    }

    private func notice<Buttons: View>(_ text: String, @ViewBuilder buttons: () -> Buttons) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(text)
                .font(.subheadline)
                .foregroundStyle(Theme.onComplementary)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                buttons()
            }
            .font(.subheadline.weight(.semibold))
            .buttonStyle(.bordered)
            .tint(Theme.primary)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.complementarySoft, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

/// + Link: a new to-do right here, or anything I already have. What's coming up first,
/// then lists and habits, then plans that already happened (linked for history).
struct LinkPickerSheet: View {
    let screen: ThingLink.End
    /// On a create or edit screen: the thing as it is so far (it may not be saved yet).
    var draft: Item?
    /// Its name, for something new that isn't an item ("Link to Gym").
    var draftName: String?
    /// On a create or edit screen: what's already shown as linked there.
    var taken: [ThingLink.End]?
    /// On a create or edit screen: the pick goes back to it instead of linking now.
    /// `movingBefore`: I said "Move it before and link it".
    var onPick: ((_ end: ThingLink.End, _ movingBefore: Bool) -> Void)?
    var onAddTodo: ((String) -> Void)?

    init(screen: ThingLink.End, draft: Item? = nil, draftName: String? = nil, taken: [ThingLink.End]? = nil,
         onPick: ((ThingLink.End, Bool) -> Void)? = nil, onAddTodo: ((String) -> Void)? = nil) {
        self.screen = screen
        self.draft = draft
        self.draftName = draftName
        self.taken = taken
        self.onPick = onPick
        self.onAddTodo = onAddTodo
    }

    @Environment(ItemStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var newTodo = ""
    /// A to-do dated after the plan it would be for: move it, or don't link it.
    @State private var lateAsk: LinkLateAsk?
    /// Linking to a plan that already happened: for history.
    @State private var pastAsk: Item?
    @State private var refused: String?
    /// "Break it into steps": the chat, with the ask typed in for me.
    @State private var breaking: String?


    private var screenItem: Item? {
        guard screen.kind == .item else { return nil }
        return draft ?? store.items.first { $0.id == screen.id }
    }

    /// My items, with the one being edited as it is on screen.
    private var allItems: [Item] {
        guard let draft else { return store.items }
        return store.items.filter { $0.id != draft.id } + [draft]
    }

    private var screenTitle: String {
        if let name = draftName?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty { return name }
        if draft != nil, let title = screenItem?.title, !title.isEmpty { return title }
        if onPick != nil, store.items.first(where: { $0.id == screen.id }) == nil,
           store.lists.first(where: { $0.id == screen.id }) == nil,
           store.habits.first(where: { $0.id == screen.id }) == nil {
            return "this"
        }
        switch screen.kind {
        case .item: return screenItem?.title ?? "this"
        case .list: return store.lists.first { $0.id == screen.id }?.name ?? "this list"
        case .entry: return store.entries.first { $0.id == screen.id }?.text ?? "this"
        case .habit: return store.habits.first { $0.id == screen.id }?.name ?? "this habit"
        }
    }

    private var takesLists: Bool { screen.kind == .item || screen.kind == .habit }
    private var takesHabits: Bool { screen.kind == .item || screen.kind == .list }

    private func isFree(_ end: ThingLink.End) -> Bool {
        guard end != screen else { return false }
        if let taken { return !taken.contains(end) }
        return !Links.isLinked(end, screen, in: store.links)
    }

    private var openItems: [Item] {
        let now = Date()
        return store.items
            .filter { Links.isOpen($0) && !Links.isPast($0, now: now, calendar: .current) && isFree(.item($0.id)) }
            .filter { Links.matches($0.title, query: query) }
            .sorted { Self.sortDate($0) < Self.sortDate($1) }
    }

    /// Dated ones by their date, undated ones last.
    private static func sortDate(_ item: Item) -> Date {
        guard item.timePrecision != .none, let start = item.startAt else { return .distantFuture }
        return start
    }

    private var earlierItems: [Item] {
        let now = Date()
        return Array(store.items
            .filter { $0.status != .dropped && Links.isPast($0, now: now, calendar: .current) && isFree(.item($0.id)) }
            .filter { Links.matches($0.title, query: query) }
            .sorted { ($0.startAt ?? $0.createdAt) > ($1.startAt ?? $1.createdAt) }
            .prefix(30))
    }

    private var freeLists: [ItemList] {
        guard takesLists else { return [] }
        // In my own order, as they are on Lists.
        return store.lists.filter { isFree(.list($0.id)) && Links.matches($0.name, query: query) }
    }

    private var freeHabits: [Habit] {
        guard takesHabits else { return [] }
        return store.habits.filter { isFree(.habit($0.id)) && Links.matches($0.name, query: query) }
    }

    var body: some View {
        NavigationStack {
            List {
                newTodoSection
                stepsSection
                comingUpSection
                listsSection
                habitsSection
                earlierSection
            }
            .searchable(text: $query, prompt: "Search plans, lists, habits")
            .navigationTitle("Link to \(screenTitle)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
            .modifier(LinkAsks(lateAsk: $lateAsk, pastAsk: $pastAsk, refused: $refused,
                               moveAndLink: { ask in
                                   let picked: ThingLink.End = ask.child.id == screen.id ? .item(ask.plan.id) : .item(ask.child.id)
                                   if let onPick {
                                       onPick(picked, true)
                                       Haptics.success()
                                       dismiss()
                                   } else {
                                       store.moveBefore([ask.child], plan: ask.plan)
                                       link(picked)
                                   }
                               },
                               linkPast: { item in link(.item(item.id)) }))
        }
        .tint(Theme.primary)
    }

    // MARK: - Sections (each its own, so the compiler keeps up)

    @ViewBuilder
    private var newTodoSection: some View {
        if let screenItem, !Links.isPast(screenItem, now: Date(), calendar: .current), query.isEmpty {
            Section {
                HStack {
                    TextField("Add a to-do…", text: $newTodo)
                        .submitLabel(.done)
                        .onSubmit(addTodo)
                    Button("Add", action: addTodo)
                        .fontWeight(.semibold)
                        .disabled(ItemStore.nonEmpty(newTodo) == nil)
                }
            } header: {
                Text("New to-do")
            } footer: {
                Text("It waits in your to-dos in the days before.")
            }
        }
    }

    /// Break it into steps: wait. suggests steps on the days before, linked to this one.
    @ViewBuilder
    private var stepsSection: some View {
        if let screenItem, store.items.contains(where: { $0.id == screenItem.id }),
           !Links.isPast(screenItem, now: Date(), calendar: .current), query.isEmpty {
            Section {
                Button {
                    breaking = Links.stepsAsk(for: screenItem)
                } label: {
                    Label("Break it into steps", systemImage: "list.number")
                        .foregroundStyle(Theme.primary)
                }
            } footer: {
                Text("wait. suggests steps on the days before. You can change them in the chat.")
            }
            .sheet(isPresented: Binding(get: { breaking != nil }, set: { if !$0 { breaking = nil } }),
                   onDismiss: { dismiss() }) {
                CaptureView(start: .prefilled(breaking ?? ""))
                    .environment(store)
            }
        }
    }

    @ViewBuilder
    private var comingUpSection: some View {
        let items: [Item] = openItems
        if !items.isEmpty {
            Section("Coming up") {
                ForEach(items) { item in
                    itemRow(item)
                }
            }
        }
    }

    @ViewBuilder
    private var earlierSection: some View {
        let items: [Item] = earlierItems
        if !items.isEmpty {
            Section {
                ForEach(items) { item in
                    itemRow(item)
                }
            } header: {
                Text("Earlier")
            } footer: {
                Text("These already happened. Linking one is for your history.")
            }
        }
    }

    @ViewBuilder
    private var listsSection: some View {
        let lists: [ItemList] = freeLists
        if !lists.isEmpty {
            Section("Lists") {
                ForEach(lists) { list in
                    listRow(list)
                }
            }
        }
    }

    @ViewBuilder
    private var habitsSection: some View {
        let habits: [Habit] = freeHabits
        if !habits.isEmpty {
            Section("Habits") {
                ForEach(habits) { habit in
                    habitRow(habit)
                }
            }
        }
    }

    private func itemRow(_ item: Item) -> some View {
        let symbol: String
        if item.status == .done {
            symbol = "checkmark.circle"
        } else if item.kind == .plan {
            symbol = "calendar"
        } else {
            symbol = "circle"
        }
        let detail: String = itemDetail(item)
        return Button {
            pick(item)
        } label: {
            HStack(spacing: 12) {
                Image(systemName: symbol)
                    .foregroundStyle(Theme.primary)
                    .frame(width: 30)
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.title).foregroundStyle(Theme.text).lineLimit(2)
                    Text(detail).font(.footnote).foregroundStyle(Theme.secondaryText)
                }
                Spacer(minLength: 0)
            }
        }
    }

    private func listRow(_ list: ItemList) -> some View {
        Button {
            link(.list(list.id))
        } label: {
            HStack(spacing: 12) {
                ListIcon(list: list, size: 30)
                Text(list.name).foregroundStyle(Theme.text)
                Spacer(minLength: 0)
            }
        }
    }

    private func habitRow(_ habit: Habit) -> some View {
        Button {
            link(.habit(habit.id))
        } label: {
            HStack(spacing: 12) {
                Text(habit.emoji).frame(width: 30)
                VStack(alignment: .leading, spacing: 2) {
                    Text(habit.name).foregroundStyle(Theme.text)
                    Text(habit.rhythm).font(.footnote).foregroundStyle(Theme.secondaryText)
                }
                Spacer(minLength: 0)
            }
        }
    }

    private func itemDetail(_ item: Item) -> String {
        Links.detail(.item(item), entries: store.entries, now: Date(), calendar: .current)
    }

    private func addTodo() {
        if let onAddTodo {
            guard ItemStore.nonEmpty(newTodo) != nil else { return }
            onAddTodo(newTodo)
            newTodo = ""
            Haptics.success()
            dismiss()
            return
        }
        guard let plan = screenItem, store.addTodo(newTodo, for: plan) != nil else { return }
        newTodo = ""
        Haptics.success()
    }

    /// An item: first the date checks (after the plan, or a plan that already happened).
    private func pick(_ item: Item) {
        let items = allItems
        let (from, to) = Links.direction(screen: screen, picked: .item(item.id), items: items)
        if from.kind == .item, to.kind == .item,
           let child = items.first(where: { $0.id == from.id }),
           let plan = items.first(where: { $0.id == to.id }),
           Links.landsAfter(child, plan: plan, calendar: .current) {
            if Links.isPast(plan, now: Date(), calendar: .current) {
                refused = "\(child.title) is after \(plan.title), which already happened, so it can't be linked."
            } else {
                lateAsk = LinkLateAsk(child: child, plan: plan)
            }
            return
        }
        if Links.isPast(item, now: Date(), calendar: .current) {
            pastAsk = item
            return
        }
        link(.item(item.id))
    }

    private func link(_ picked: ThingLink.End) {
        if let onPick {
            onPick(picked, false)
            Haptics.success()
            dismiss()
            return
        }
        store.link(picked, with: screen)
        Haptics.success()
        dismiss()
    }
}

/// A to-do dated after the plan it would be for.
struct LinkLateAsk: Identifiable {
    let child: Item
    let plan: Item
    var id: String { child.id }
}

/// The questions + Link can ask before linking, kept apart so the sheet's body stays small.
private struct LinkAsks: ViewModifier {
    @Binding var lateAsk: LinkLateAsk?
    @Binding var pastAsk: Item?
    @Binding var refused: String?
    let moveAndLink: (LinkLateAsk) -> Void
    let linkPast: (Item) -> Void

    func body(content: Content) -> some View {
        content
            .confirmationDialog(lateTitle, isPresented: lateShown, titleVisibility: .visible, presenting: lateAsk) { ask in
                Button("Move it before and link it") { moveAndLink(ask) }
                Button("Don't link it", role: .cancel) {}
            } message: { _ in
                Text("A to-do for a plan goes before it.")
            }
            .confirmationDialog(pastTitle, isPresented: pastShown, titleVisibility: .visible, presenting: pastAsk) { item in
                Button("Link it for my history") { linkPast(item) }
                Button("Cancel", role: .cancel) {}
            }
            .alert(refused ?? "", isPresented: refusedShown) {
                Button("OK", role: .cancel) {}
            }
    }

    private var lateTitle: String {
        guard let lateAsk else { return "" }
        return "\(lateAsk.child.title) is after \(lateAsk.plan.title)"
    }

    private var pastTitle: String {
        guard let pastAsk else { return "" }
        return "\(pastAsk.title) already happened"
    }

    private var lateShown: Binding<Bool> {
        Binding(get: { lateAsk != nil }, set: { if !$0 { lateAsk = nil } })
    }

    private var pastShown: Binding<Bool> {
        Binding(get: { pastAsk != nil }, set: { if !$0 { pastAsk = nil } })
    }

    private var refusedShown: Binding<Bool> {
        Binding(get: { refused != nil }, set: { if !$0 { refused = nil } })
    }
}

/// Pick from a list: the place (or anything) comes from one of my lists, in their own
/// order, with search.
struct ListEntryPicker: View {
    let onPick: (ListEntry) -> Void

    @Environment(ItemStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    private func entries(of list: ItemList) -> [ListEntry] {
        store.entries.filter {
            $0.listId == list.id && $0.deletedAt == nil
                && (Links.matches($0.text, query: query) || Links.matches(list.name, query: query))
        }
    }

    var body: some View {
        NavigationStack {
            List {
                ForEach(store.lists) { list in
                    let rows = entries(of: list)
                    if !rows.isEmpty {
                        Section {
                            ForEach(rows) { entry in
                                Button {
                                    onPick(entry)
                                    Haptics.success()
                                    dismiss()
                                } label: {
                                    HStack(spacing: 12) {
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(entry.text).foregroundStyle(Theme.text)
                                            if let place = entry.place {
                                                Text(place.label).font(.footnote).foregroundStyle(Theme.secondaryText).lineLimit(1)
                                            } else if let location = entry.location, !location.isEmpty {
                                                Text(location).font(.footnote).foregroundStyle(Theme.secondaryText).lineLimit(1)
                                            }
                                        }
                                        Spacer(minLength: 0)
                                        if entry.isDone || entry.lovedAt != nil {
                                            Text(entry.lovedAt != nil ? "Loved it" : "Done")
                                                .font(.caption)
                                                .foregroundStyle(Theme.secondaryText)
                                        }
                                    }
                                }
                            }
                        } header: {
                            Text(list.name)
                        }
                    }
                }
            }
            .searchable(text: $query, prompt: "Search your lists")
            .navigationTitle("Pick from a list")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
        .tint(Theme.primary)
    }
}
