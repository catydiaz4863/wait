import SwiftUI

/// The Someday pile: things with no time on purpose (maybes, plans without a date).
/// To-dos that matter get a time on the schedule instead (see Slotting).
struct TodosView: View {
    let now: Date

    @Environment(ItemStore.self) private var store
    @State private var editorTarget: ItemEditorView.Target?

    var body: some View {
        let agenda = Agenda.build(from: store.items, now: now)
        let someday = agenda.anytime.filter { !Slotting.needsTime($0) }
        let plans = someday.filter { $0.kind == .plan }
        let maybes = someday.filter { $0.kind != .plan }

        NavigationStack {
            List {
                if someday.isEmpty {
                    Section {
                        Text("Nothing in Someday ✨")
                            .foregroundStyle(Theme.secondaryText)
                            .listRowBackground(Theme.surface)
                    }
                }
                section("Plans without a date", plans, showsDay: false)
                section("Maybe someday", maybes, showsDay: false)
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .foregroundStyle(Theme.text)
            .navigationTitle("Someday")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        editorTarget = .new
                    } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel("Add something")
                }
            }
        }
        .sheet(item: $editorTarget) { target in
            ItemEditorView(target: target)
                .environment(store)
        }
    }

    @ViewBuilder
    private func section(_ title: String, _ items: [Item], showsDay: Bool) -> some View {
        if !items.isEmpty {
            Section {
                ForEach(items) { row($0, showsDay: showsDay) }
            } header: {
                SectionTitle(title)
            }
        }
    }

    private func row(_ item: Item, showsDay: Bool) -> some View {
        ItemRowView(item: item, now: now, showsDay: showsDay,
                    links: PlanLinks.lines(for: item, lists: store.lists, entries: store.entries)) {
            ItemRowActions.toggleDone(item, store: store)
        }
        .itemRowActions(item, store: store) { editorTarget = .edit(item) }
    }
}
