import SwiftUI

/// The Calendar tab: Month, Week, 3 Day and Agenda, like a regular calendar app.
/// Swipe sideways to move; "Today" jumps back. The mode is remembered.
struct CalendarView: View {
    enum Mode: String, CaseIterable, Identifiable {
        case month, week, threeDay, agenda

        var id: String { rawValue }

        var label: String {
            switch self {
            case .month: return "Month"
            case .week: return "Week"
            case .threeDay: return "3 Day"
            case .agenda: return "Agenda"
            }
        }
    }

    let now: Date

    @Environment(ItemStore.self) private var store
    @AppStorage("calendarMode") private var modeRaw = Mode.month.rawValue
    @State private var grid: MonthGrid
    /// The day I'm looking at: the selected day in Month, the first day in 3 Day,
    /// a day of the week in Week.
    @State private var selected: Date
    @State private var editorTarget: ItemEditorView.Target?

    private let calendar = Calendar.current

    init(now: Date) {
        self.now = now
        _grid = State(initialValue: MonthGrid(containing: now))
        _selected = State(initialValue: Calendar.current.startOfDay(for: now))
    }

    private var mode: Mode { Mode(rawValue: modeRaw) ?? .month }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("View", selection: $modeRaw) {
                    ForEach(Mode.allCases) { mode in
                        Text(mode.label).tag(mode.rawValue)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)

                switch mode {
                case .month:
                    MonthModeView(
                        now: now, grid: $grid, selected: $selected,
                        open: { editorTarget = .edit($0) }, new: { editorTarget = .newOn($0) })
                case .week:
                    DayColumnsView(
                        days: CalendarLayout.days(
                            from: CalendarLayout.weekStart(for: selected, calendar: calendar), count: 7, calendar: calendar),
                        now: now, compact: true,
                        open: { editorTarget = .edit($0) }, new: { editorTarget = .newAt($0) },
                        move: { step in shift(days: 7 * step) })
                case .threeDay:
                    DayColumnsView(
                        days: CalendarLayout.days(from: selected, count: 3, calendar: calendar),
                        now: now, compact: false,
                        open: { editorTarget = .edit($0) }, new: { editorTarget = .newAt($0) },
                        move: { step in shift(days: 3 * step) })
                case .agenda:
                    AgendaModeView(now: now, open: { editorTarget = .edit($0) })
                }
            }
            .background(Theme.background)
            .foregroundStyle(Theme.text)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if mode == .week || mode == .threeDay {
                        HStack(spacing: 0) {
                            Button { shift(days: -(mode == .week ? 7 : 3)) } label: {
                                Image(systemName: "chevron.left")
                            }
                            .accessibilityLabel("Earlier")
                            Button { shift(days: mode == .week ? 7 : 3) } label: {
                                Image(systemName: "chevron.right")
                            }
                            .accessibilityLabel("Later")
                        }
                    }
                }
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

    private var title: String {
        switch mode {
        case .month, .agenda:
            return mode == .agenda ? "Agenda" : grid.month.formatted(.dateTime.month(.wide).year())
        case .week, .threeDay:
            return selected.formatted(.dateTime.month(.wide).year())
        }
    }

    private func shift(days: Int) {
        guard let moved = calendar.date(byAdding: .day, value: days, to: selected) else { return }
        withAnimation(.snappy) { selected = moved }
        grid = MonthGrid(containing: moved, calendar: calendar)
        Haptics.light()
    }

    private func jump(to date: Date) {
        withAnimation(.snappy) {
            grid = MonthGrid(containing: date, calendar: calendar)
            selected = calendar.startOfDay(for: date)
        }
    }
}

// MARK: - Month

/// A month at a glance: dots on busy days, tap a day to see (or add to) it.
/// Swipe sideways for the next or previous month.
private struct MonthModeView: View {
    let now: Date
    @Binding var grid: MonthGrid
    @Binding var selected: Date
    let open: (Item) -> Void
    let new: (Date) -> Void

    @Environment(ItemStore.self) private var store
    private let calendar = Calendar.current
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 0), count: 7)

    var body: some View {
        let byDay = grid.itemsByDay(store.items, calendar: calendar)
        let dayItems = byDay[selected] ?? []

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
                .gesture(DragGesture(minimumDistance: 30).onEnded { value in
                    guard abs(value.translation.width) > abs(value.translation.height) else { return }
                    move(by: value.translation.width < 0 ? 1 : -1)
                })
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
                    .itemRowActions(item, store: store) { open(item) }
                }
                Button {
                    new(selected)
                } label: {
                    Label("Add to this day", systemImage: "plus")
                }
                .listRowBackground(Theme.surface)
            } header: {
                SectionTitle(dayTitle)
            }
        }
        .scrollContentBackground(.hidden)
    }

    private var monthHeader: some View {
        HStack {
            Text(grid.month.formatted(.dateTime.month(.wide).year()))
                .font(.title3.weight(.bold))
            Spacer()
            Button { move(by: -1) } label: {
                Image(systemName: "chevron.left").padding(8)
            }
            .accessibilityLabel("Previous month")
            Button { move(by: 1) } label: {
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
        let pending = items.filter { $0.status != .done }
        let hasPlan = pending.contains { $0.kind == .plan }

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
                    ForEach(0..<min(pending.count, 3), id: \.self) { index in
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
        .accessibilityLabel(accessibilityLabel(day, count: pending.count))
    }

    private var dayTitle: String {
        if calendar.isDate(selected, inSameDayAs: now) { return "Today" }
        return selected.formatted(.dateTime.weekday(.wide).month(.abbreviated).day())
    }

    private func move(by months: Int) {
        withAnimation(.snappy) {
            grid = grid.shifted(by: months, calendar: calendar)
            selected = grid.days.first { calendar.isDate($0, inSameDayAs: now) } ?? grid.month
        }
        Haptics.light()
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

// MARK: - Week and 3 Day

/// Days side by side on an hour timeline: all-day things in a strip on top,
/// timed things as blocks, a line at the current time. Tap an empty hour to add
/// a plan there; swipe sideways to move.
private struct DayColumnsView: View {
    let days: [Date]
    let now: Date
    /// Week: narrow columns, shorter labels.
    let compact: Bool
    let open: (Item) -> Void
    let new: (Date) -> Void
    let move: (Int) -> Void

    @Environment(ItemStore.self) private var store
    private let calendar = Calendar.current
    private let hourHeight: CGFloat = 52
    private let gutter: CGFloat = 40

    var body: some View {
        let laidOut = days.map { CalendarLayout.layout(store.items, on: $0, calendar: calendar) }

        VStack(spacing: 0) {
            header
            if laidOut.contains(where: { !$0.allDay.isEmpty }) {
                allDayStrip(laidOut)
            }
            Divider()
            ScrollViewReader { proxy in
                ScrollView {
                    ZStack(alignment: .topLeading) {
                        hourGrid
                        HStack(spacing: 0) {
                            Color.clear.frame(width: gutter)
                            ForEach(laidOut, id: \.date) { day in
                                dayColumn(day)
                                    .frame(maxWidth: .infinity)
                                    .overlay(alignment: .leading) {
                                        Rectangle().fill(Theme.text.opacity(0.06)).frame(width: 0.5)
                                    }
                            }
                        }
                    }
                    .frame(height: hourHeight * 24)
                    .padding(.top, 8)
                }
                .onAppear { scrollToNow(proxy) }
                .onChange(of: days.first) { _, _ in scrollToNow(proxy) }
            }
        }
        .simultaneousGesture(DragGesture(minimumDistance: 30).onEnded { value in
            let sideways = abs(value.translation.width) > abs(value.translation.height) * 1.5
            guard sideways, abs(value.translation.width) > 60 else { return }
            move(value.translation.width < 0 ? 1 : -1)
        })
    }

    private var header: some View {
        HStack(spacing: 0) {
            Color.clear.frame(width: gutter, height: 1)
            ForEach(days, id: \.self) { day in
                let isToday = calendar.isDate(day, inSameDayAs: now)
                VStack(spacing: 2) {
                    Text(day.formatted(.dateTime.weekday(compact ? .narrow : .abbreviated)))
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(isToday ? Theme.accent : Theme.secondaryText)
                    Text(day.formatted(.dateTime.day()))
                        .font(.callout.weight(isToday ? .bold : .regular))
                        .monospacedDigit()
                        .frame(width: 30, height: 30)
                        .background { if isToday { Circle().fill(Theme.accent) } }
                        .foregroundStyle(isToday ? Theme.onAccent : Theme.text)
                }
                .frame(maxWidth: .infinity)
                .contentShape(Rectangle())
                .onTapGesture { new(defaultTime(on: day)) }
                .accessibilityLabel(day.formatted(.dateTime.weekday(.wide).month(.wide).day()))
            }
        }
        .padding(.bottom, 6)
    }

    private func allDayStrip(_ laidOut: [CalendarLayout.Day]) -> some View {
        HStack(alignment: .top, spacing: 0) {
            Text("all-day")
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(Theme.secondaryText)
                .frame(width: gutter)
                .padding(.top, 4)
            ForEach(laidOut, id: \.date) { day in
                VStack(spacing: 2) {
                    ForEach(day.allDay.prefix(2)) { item in
                        Button { open(item) } label: {
                            Text(item.title)
                                .font(.system(size: compact ? 9 : 11, weight: .semibold))
                                .lineLimit(1)
                                .padding(.horizontal, 4)
                                .padding(.vertical, 3)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(chipColor(item), in: RoundedRectangle(cornerRadius: 4))
                                .foregroundStyle(item.kind == .plan ? Theme.onAccent : Theme.text)
                                .opacity(item.status == .done ? 0.5 : 1)
                        }
                        .buttonStyle(.plain)
                    }
                    if day.allDay.count > 2 {
                        Text("+\(day.allDay.count - 2)")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(Theme.secondaryText)
                    }
                }
                .padding(.horizontal, 1)
                .frame(maxWidth: .infinity)
            }
        }
        .padding(.bottom, 6)
    }

    private var hourGrid: some View {
        VStack(spacing: 0) {
            ForEach(0..<24, id: \.self) { hour in
                HStack(alignment: .top, spacing: 4) {
                    Text(hour == 0 ? "" : Rhythm.clock(hour * 60).replacingOccurrences(of: " ", with: "\u{2009}"))
                        .font(.system(size: 9, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(Theme.secondaryText)
                        .frame(width: gutter - 4, alignment: .trailing)
                        .offset(y: -6)
                    Rectangle()
                        .fill(Theme.text.opacity(0.08))
                        .frame(height: 0.5)
                }
                .frame(height: hourHeight, alignment: .top)
                .id(hour)
            }
        }
    }

    private func dayColumn(_ day: CalendarLayout.Day) -> some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            ZStack(alignment: .topLeading) {
                // Tap an empty spot: a new plan at that half hour.
                Color.clear
                    .contentShape(Rectangle())
                    .onTapGesture { location in
                        let minutes = Int(location.y / hourHeight * 60) / 30 * 30
                        if let moment = calendar.date(byAdding: .minute, value: min(minutes, 23 * 60 + 30), to: day.date) {
                            new(moment)
                        }
                    }

                ForEach(day.blocks) { block in
                    let columnWidth = width / CGFloat(block.columns)
                    BlockView(block: block, compact: compact)
                        .frame(width: max(columnWidth - 2, 8),
                               height: max(CGFloat(block.end - block.start) / 60 * hourHeight - 2, 16))
                        .offset(x: columnWidth * CGFloat(block.column) + 1,
                                y: CGFloat(block.start) / 60 * hourHeight + 1)
                        .onTapGesture { open(block.item) }
                }

                if calendar.isDate(day.date, inSameDayAs: now) {
                    let minute = calendar.component(.hour, from: now) * 60 + calendar.component(.minute, from: now)
                    nowLine
                        .frame(width: width)
                        .offset(y: CGFloat(minute) / 60 * hourHeight - 4)
                        .allowsHitTesting(false)
                }
            }
        }
    }

    private var nowLine: some View {
        HStack(spacing: 0) {
            Circle().fill(Color.red).frame(width: 8, height: 8)
            Rectangle().fill(Color.red).frame(height: 1.5)
        }
    }

    private func chipColor(_ item: Item) -> Color {
        item.kind == .plan ? Theme.accent : Theme.brandSurface
    }

    /// Tapping a day's header: a new plan at the next hour today, else 9 AM.
    private func defaultTime(on day: Date) -> Date {
        if calendar.isDate(day, inSameDayAs: now) {
            let next = calendar.component(.hour, from: now) + 1
            return calendar.date(bySettingHour: min(next, 23), minute: 0, second: 0, of: day) ?? day
        }
        return calendar.date(bySettingHour: 9, minute: 0, second: 0, of: day) ?? day
    }

    private func scrollToNow(_ proxy: ScrollViewProxy) {
        let showsToday = days.contains { calendar.isDate($0, inSameDayAs: now) }
        let hour = showsToday ? max(calendar.component(.hour, from: now) - 1, 0) : 8
        proxy.scrollTo(min(hour, 17), anchor: .top)
    }
}

/// One timed thing on the timeline.
private struct BlockView: View {
    let block: CalendarLayout.Block
    let compact: Bool

    private var item: Item { block.item }
    private var isPlan: Bool { item.kind == .plan }
    private var isDone: Bool { item.status == .done }

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(item.title)
                .font(.system(size: compact ? 10 : 12, weight: .semibold))
                .strikethrough(isDone)
                .lineLimit(block.end - block.start >= 45 ? 2 : 1)
            if block.end - block.start >= 45, !compact {
                Text(ItemFormat.scheduleLabel(for: item))
                    .font(.system(size: 10))
                    .opacity(0.8)
                    .lineLimit(1)
            }
            if block.end - block.start >= 75, !compact, let place = item.location {
                Text(place)
                    .font(.system(size: 10))
                    .opacity(0.8)
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 2)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(isPlan ? Theme.accent : Theme.brandSurface, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
        .overlay(alignment: .leading) {
            if !isPlan {
                RoundedRectangle(cornerRadius: 2).fill(Theme.accent).frame(width: 3)
            }
        }
        .foregroundStyle(isPlan ? Theme.onAccent : Theme.text)
        .opacity(isDone ? 0.5 : 1)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Agenda

/// Everything coming up, day by day, for the next few months. Empty days are skipped.
private struct AgendaModeView: View {
    let now: Date
    let open: (Item) -> Void

    @Environment(ItemStore.self) private var store
    private let calendar = Calendar.current

    var body: some View {
        let days = CalendarLayout.agenda(store.items, from: now, days: 120, calendar: calendar)

        List {
            if days.isEmpty {
                Text("Nothing coming up ✨")
                    .foregroundStyle(Theme.secondaryText)
                    .listRowBackground(Theme.surface)
            }
            ForEach(days) { day in
                Section {
                    ForEach(day.items) { item in
                        ItemRowView(item: item, now: now, showsDay: false,
                                    links: PlanLinks.lines(for: item, lists: store.lists, entries: store.entries)) {
                            ItemRowActions.toggleDone(item, store: store)
                        }
                        .itemRowActions(item, store: store) { open(item) }
                    }
                } header: {
                    SectionTitle(ItemFormat.dayHeader(day.day, now: now, calendar: calendar))
                }
            }
        }
        .scrollContentBackground(.hidden)
    }
}
