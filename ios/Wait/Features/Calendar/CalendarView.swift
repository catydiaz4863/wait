import SwiftUI

/// A month at a glance: dots on busy days, tap a day to see (or add to) it.
struct CalendarView: View {
    let now: Date

    @Environment(ItemStore.self) private var store
    @State private var grid: MonthGrid
    @State private var selected: Date
    @State private var editorTarget: ItemEditorView.Target?

    private let calendar = Calendar.current
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 0), count: 7)

    init(now: Date) {
        self.now = now
        _grid = State(initialValue: MonthGrid(containing: now))
        _selected = State(initialValue: Calendar.current.startOfDay(for: now))
    }

    var body: some View {
        let byDay = grid.itemsByDay(store.items, calendar: calendar)
        let dayItems = byDay[selected] ?? []

        NavigationStack {
            List {
                Section {
                    monthHeader
                    weekdayHeader
                    LazyVGrid(columns: columns, spacing: 6) {
                        ForEach(Array(grid.cells.enumerated()), id: \.offset) { _, day in
                            if let day {
                                dayCell(day, items: byDay[day] ?? [])
                            } else {
                                Color.clear.frame(height: 44)
                            }
                        }
                    }
                    .padding(.bottom, 4)
                }
                .listRowBackground(Theme.surface)
                .listRowSeparator(.hidden)

                Section {
                    if dayItems.isEmpty {
                        Text("Nothing planned")
                            .foregroundStyle(Theme.secondaryText)
                            .listRowBackground(Theme.surface)
                    }
                    ForEach(dayItems) { item in
                        ItemRowView(item: item, now: now, showsDay: false,
                                    links: PlanLinks.lines(for: item, lists: store.lists, entries: store.entries)) {
                            ItemRowActions.toggleDone(item, store: store)
                        }
                        .itemRowActions(item, store: store) { editorTarget = .edit(item) }
                    }
                    Button {
                        editorTarget = .newOn(selected)
                    } label: {
                        Label("Add to this day", systemImage: "plus")
                    }
                    .listRowBackground(Theme.surface)
                } header: {
                    SectionTitle(dayTitle)
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .foregroundStyle(Theme.text)
            .navigationTitle("Calendar")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Today") { jump(to: now) }
                }
            }
        }
        .sheet(item: $editorTarget) { target in
            ItemEditorView(target: target)
                .environment(store)
        }
    }

    // MARK: - Grid

    private var monthHeader: some View {
        HStack {
            Text(grid.month.formatted(.dateTime.month(.wide).year()))
                .font(.title3.weight(.bold))
            Spacer()
            Button {
                move(by: -1)
            } label: {
                Image(systemName: "chevron.left").padding(8)
            }
            .accessibilityLabel("Previous month")
            Button {
                move(by: 1)
            } label: {
                Image(systemName: "chevron.right").padding(8)
            }
            .accessibilityLabel("Next month")
        }
        .buttonStyle(.borderless)
    }

    private var weekdayHeader: some View {
        HStack(spacing: 0) {
            ForEach(Array(MonthGrid.weekdaySymbols(calendar: calendar).enumerated()), id: \.offset) { _, symbol in
                Text(symbol)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Theme.secondaryText)
                    .frame(maxWidth: .infinity)
            }
        }
    }

    private func dayCell(_ day: Date, items: [Item]) -> some View {
        let isSelected = day == selected
        let isToday = calendar.isDate(day, inSameDayAs: now)
        let open = items.filter { $0.status != .done }
        let hasPlan = open.contains { $0.kind == .plan }

        return Button {
            selected = day
            Haptics.light()
        } label: {
            VStack(spacing: 3) {
                Text(day.formatted(.dateTime.day()))
                    .font(.callout.weight(isToday || isSelected ? .bold : .regular))
                    .monospacedDigit()
                    .frame(width: 32, height: 32)
                    .background {
                        if isSelected {
                            Circle().fill(Theme.accent)
                        } else if isToday {
                            Circle().stroke(Theme.accent, lineWidth: 1.5)
                        }
                    }
                    .foregroundStyle(isSelected ? Theme.onAccent : Theme.text)

                HStack(spacing: 3) {
                    ForEach(0..<min(open.count, 3), id: \.self) { index in
                        Circle()
                            .fill(index == 0 && hasPlan ? Theme.accent : Theme.secondaryText.opacity(0.6))
                            .frame(width: 5, height: 5)
                    }
                }
                .frame(height: 5)
            }
            .frame(maxWidth: .infinity, minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(accessibilityLabel(day, count: open.count))
    }

    // MARK: - Helpers

    private var dayTitle: String {
        if calendar.isDate(selected, inSameDayAs: now) { return "Today" }
        return selected.formatted(.dateTime.weekday(.wide).month(.abbreviated).day())
    }

    private func move(by months: Int) {
        grid = grid.shifted(by: months, calendar: calendar)
        selected = grid.days.first { calendar.isDate($0, inSameDayAs: now) } ?? grid.month
    }

    private func jump(to date: Date) {
        grid = MonthGrid(containing: date, calendar: calendar)
        selected = calendar.startOfDay(for: date)
    }

    private func accessibilityLabel(_ day: Date, count: Int) -> String {
        let name = day.formatted(.dateTime.weekday(.wide).month(.wide).day())
        switch count {
        case 0: return name
        case 1: return "\(name), 1 thing"
        default: return "\(name), \(count) things"
        }
    }
}
