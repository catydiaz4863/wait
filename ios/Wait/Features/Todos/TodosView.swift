import SwiftUI

/// Every to-do in one calm list: today, coming up, then musts and maybes.
/// (Plans live on Home and in the Calendar.)
struct TodosView: View {
    let now: Date

    @Environment(ItemStore.self) private var store
    @State private var editorTarget: ItemEditorView.Target?
    @State private var showsDone = false

    var body: some View {
        let agenda = Agenda.build(from: store.items, now: now)
        let today = agenda.today.filter { $0.kind != .plan }
        let musts = agenda.anytime.filter { $0.importance == .must }
        let maybes = agenda.anytime.filter { $0.importance == .nice }
        let isEmpty = today.isEmpty && agenda.upcomingTodos.isEmpty && agenda.anytime.isEmpty

        NavigationStack {
            List {
                if isEmpty {
                    Section {
                        Text("No to-dos. Enjoy it ✨")
                            .foregroundStyle(Theme.secondaryText)
                            .listRowBackground(Theme.surface)
                    }
                }
                section("Today", today, showsDay: false)
                section("Coming up", agenda.upcomingTodos, showsDay: true)
                section("Must do", musts, showsDay: false)
                section("Maybe someday", maybes, showsDay: false)

                if !agenda.doneToday.isEmpty || agenda.doneThisWeek > 0 {
                    Section {
                        DisclosureGroup(isExpanded: $showsDone) {
                            ForEach(agenda.doneToday) { row($0, showsDay: false) }
                        } label: {
                            Text(DoneLabel.text(today: agenda.doneToday.count, week: agenda.doneThisWeek))
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(Theme.secondaryText)
                        }
                        .listRowBackground(Theme.surface)
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .foregroundStyle(Theme.text)
            .navigationTitle("To-dos")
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
        ItemRowView(item: item, now: now, showsDay: showsDay) {
            ItemRowActions.toggleDone(item, store: store)
        }
        .itemRowActions(item, store: store) { editorTarget = .edit(item) }
    }
}
