import SwiftUI

/// ✅ To-dos (49.2): every to-do in one place, pinned first in Lists. Today, This week,
/// Later, Anytime (no date), and plans without a date folded at the bottom. Dated ones
/// also show on the calendar; undated ones never land there by themselves.
struct TodosView: View {
    /// The id Lists navigates to for this page (no real list has it).
    static let routeId = "wait.todos"

    let now: Date
    /// Opened on its own (a sheet from Home) rather than inside Lists' navigation.
    var standalone = true

    @Environment(ItemStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var editorTarget: ItemEditorView.Target?
    @State private var newTitle = ""
    @State private var showsSomeday = false
    @FocusState private var typing: Bool

    var body: some View {
        if standalone {
            NavigationStack {
                page
                    .toolbar {
                        ToolbarItem(placement: .topBarLeading) {
                            Button("Done") { dismiss() }
                        }
                    }
            }
        } else {
            page
        }
    }

    private var page: some View {
        let groups = TodoGroups.build(store.items, letGo: Missed.letGoIds(), now: now, calendar: .current)
        return List {
            if groups.openCount == 0 && groups.doneToday.isEmpty {
                Section {
                    Text(brand: "Nothing to do ✨ Add one below, or tell wait. \u{201C}I need to fix my bike light\u{201D}.")
                        .font(.subheadline)
                        .foregroundStyle(Theme.secondaryText)
                        .listRowBackground(Theme.surface)
                }
            }
            section("Today", groups.today + groups.doneToday)
            section("This week", groups.thisWeek)
            section("Later", groups.later)
            section("Anytime · no date", groups.anytime)

            if !groups.someday.isEmpty {
                Section {
                    DisclosureGroup(isExpanded: $showsSomeday) {
                        ForEach(groups.someday) { row($0) }
                    } label: {
                        Text("💭 Maybe someday · \(groups.someday.count)")
                            .font(.body.weight(.semibold))
                    }
                    .listRowBackground(Theme.surface)
                }
            }

            Section {
                HStack(spacing: 10) {
                    Image(systemName: "plus")
                        .foregroundStyle(Theme.secondaryText)
                    TextField("Add a to-do", text: $newTitle)
                        .focused($typing)
                        .submitLabel(.done)
                        .onSubmit(addTodo)
                }
                .listRowBackground(Theme.surface)
            } footer: {
                Text("No date: it stays here, in Anytime. Give it a day and it's on your calendar too.")
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .foregroundStyle(Theme.text)
        .navigationTitle("To-dos")
        .navigationBarTitleDisplayMode(.large)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    editorTarget = .new
                } label: {
                    Image(systemName: "plus")
                }
                .accessibilityLabel("Add a to-do")
            }
        }
        .sheet(item: $editorTarget) { target in
            ItemEditorView(target: target)
                .environment(store)
        }
        .tint(Theme.primary)
    }

    @ViewBuilder
    private func section(_ title: String, _ items: [Item]) -> some View {
        if !items.isEmpty {
            Section {
                ForEach(items) { row($0) }
            } header: {
                SectionTitle(title)
            }
        }
    }

    private func row(_ item: Item) -> some View {
        HStack(spacing: 8) {
            ItemRowView(item: item, now: now, showsDay: false,
                        links: store.linkLines(for: item) + PlanLinks.lines(for: item, lists: store.lists, entries: store.entries)) {
                ItemRowActions.toggleDone(item, store: store)
            }
            if let tag = TodoGroups.tag(item, now: now, calendar: .current) {
                Text(TodoGroups.isTimed(item) ? "📅 " + tag : tag)
                    .font(.caption.weight(.bold))
                    .lineLimit(1)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(TodoGroups.isTimed(item) ? Theme.primarySoft : Theme.surfaceSecondary,
                                in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .foregroundStyle(Theme.text)
                    .fixedSize()
            }
        }
        .listRowBackground(Theme.surface)
        .itemRowActions(item, store: store) { editorTarget = .edit(item) }
    }

    /// Typed at the bottom: a to-do with no date (Anytime).
    private func addTodo() {
        let title = newTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return }
        var item = Item(title: title)
        item.kind = .task
        item.timePrecision = .none
        store.add(item)
        Haptics.light()
        newTitle = ""
        typing = true
    }
}
