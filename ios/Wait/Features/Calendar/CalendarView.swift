import SwiftUI

/// The Calendar tab: Month, Week and 3 Day, for seeing my time. One header for all
/// three ("Dec 6 – 12  ‹ ›  Today"). Swipe sideways to move; "Today" jumps back.
/// The mode is remembered; the first time it follows "How do you plan?".
/// The Calendar's All / Personal / Work / School filter (38.1, 38.2). Remembered.
/// It only filters this screen: friends never see my schedule.
enum CalendarArea {
    static let key = "calendarAreaFilter"
}

struct CalendarView: View {
    enum Mode: String, CaseIterable, Identifiable {
        case month, week, threeDay

        var id: String { rawValue }

        var label: String {
            switch self {
            case .month: return "Month"
            case .week: return "Week"
            case .threeDay: return "3 Day"
            }
        }
    }

    let now: Date

    @Environment(ItemStore.self) private var store
    /// "" until I pick one (an old "agenda" counts as not picked).
    @AppStorage("calendarMode") private var modeRaw = ""
    @State private var grid: MonthGrid
    /// The day I'm looking at: the selected day in Month, the first day in 3 Day,
    /// a day of the week in Week.
    @State private var selected: Date
    @State private var editorTarget: ItemEditorView.Target?
    @State private var editorOccurrence: Date?
    /// The + and tapping an empty spot (37.1): the simple Add form.
    @State private var adding: AddStart?
    /// A calendar event from the phone: its own read-only sheet.
    @State private var phoneEvent: Item?
    /// An invite I haven't answered (the outline, 36.1): Yes · Maybe · Can't go.
    @State private var answering: AnswerNeeded?
    /// "Got a work schedule? 📸": once, with no hours set up yet.
    @AppStorage("calendarScheduleTipSeen") private var scheduleTipSeen = false
    @AppStorage(CalendarArea.key) private var areaRaw = ""
    @AppStorage(Areas.enabledKey) private var areasOn = false
    /// "👥 See with…" (40.1): while anyone is picked, one day with a column each.
    @State private var seeWith = SeeWith()
    @State private var seeDay: Date
    @State private var pickingPeople = false
    @State private var friends = Friends.shared
    /// 1 or 2 days with friends (40.11).
    @AppStorage(SeeWithLayout.daysKey) private var seeDays = 1
    /// 44: Month with friends (dots on days we're free together), or the day view.
    @State private var seeMonth = false
    /// The month on screen in See with… Month: this one, or the next if the shared week runs into it.
    @State private var seeMonthShown: Date

    private let calendar = Calendar.current

    init(now: Date) {
        self.now = now
        _grid = State(initialValue: MonthGrid(containing: now))
        _selected = State(initialValue: Calendar.current.startOfDay(for: now))
        _seeDay = State(initialValue: Calendar.current.startOfDay(for: now))
        _seeMonthShown = State(initialValue: MonthGrid(containing: now).month)
    }

    private var seeing: Bool { !seeWith.isEmpty }

    /// Mine opens the editor; a calendar event from the phone opens its read-only sheet.
    private func open(_ item: Item) {
        if AnswerNeeded.isStandIn(item) {
            answering = AnswerNeeded.current(now: now).first { $0.id == item.id }
        } else if CalendarMirror.isEvent(item) {
            phoneEvent = item
        } else {
            // A later date of a repeat opens on that date (Skip, Delete act on it).
            editorOccurrence = Repeats.isProjection(item) ? item.startAt : nil
            editorTarget = .edit(store.seriesItem(for: item))
        }
    }

    private var mode: Mode { Mode(rawValue: modeRaw) ?? Self.defaultMode(SetupAnswers.current().planning) }

    /// By-the-hour planners see their days; messy ones the month; in between, the week.
    static func defaultMode(_ planning: SetupAnswers.Planning) -> Mode {
        switch planning {
        case .byTheHour: return .threeDay
        case .inBetween: return .week
        case .messy: return .month
        }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                header

                if seeing && seeMonth {
                    SeeWithMonthView(
                        picks: $seeWith, month: seeMonthShown, selected: $seeDay, now: now,
                        new: { adding = $0 }, edit: { pickingPeople = true },
                        openDay: { day in
                            withAnimation(.easeInOut(duration: 0.25)) {
                                seeDay = day
                                seeMonth = false
                            }
                        })
                        .transition(.opacity)
                } else if seeing {
                    SeeWithDayView(
                        picks: $seeWith, day: $seeDay, now: now,
                        new: { adding = $0 }, edit: { pickingPeople = true })
                        .transition(.opacity)
                } else {
                    calendarBody
                }
            }
            .background(Theme.background)
            .foregroundStyle(Theme.text)
            .toolbar(.hidden, for: .navigationBar)
        }
        // An area that isn't offered any more (its hours deleted): back to All everywhere.
        .onChange(of: chipAreas, initial: true) { _, _ in
            if shownArea != areaRaw { areaRaw = "" }
        }
        // The floating + (39.4, drawn in RootView) starts on the day I'm looking at.
        .onChange(of: AppRouter.shared.addTap) { _, tap in
            if tap?.screen == .calendar { adding = AddStart(day: seeing ? seeDay : selected) }
        }
        // "Plan with Angel" (47.1): straight to See with… with them picked.
        .onChange(of: AppRouter.shared.seeWithFriend, initial: true) { _, id in
            guard let id else { return }
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(350))  // once the sheets have closed
                AppRouter.shared.seeWithFriend = nil
                TipLog.markUsed(.seeWith)
                if seeWith.isEmpty {
                    seeMonth = mode == .month
                    seeMonthShown = MonthGrid(containing: now, calendar: calendar).month
                    seeDay = calendar.startOfDay(for: now)
                }
                withAnimation(.snappy) { seeWith = SeeWith(friendIds: [id]) }
            }
        }
        .onChange(of: AppRouter.shared.seeWithTap, initial: true) { _, tap in
            guard tap != nil else { return }
            AppRouter.shared.seeWithTap = nil
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(350))  // once the tab has switched
                pickingPeople = true
            }
        }
        .sheet(isPresented: $pickingPeople) {
            SeeWithPicker(start: seeWith) { picks in
                if !picks.isEmpty { TipLog.markUsed(.seeWith) }
                // Picking people from Month opens their month (44); else their day.
                if seeWith.isEmpty, !picks.isEmpty {
                    seeMonth = mode == .month
                    seeMonthShown = MonthGrid(containing: now, calendar: calendar).month
                    if seeMonth { seeDay = calendar.startOfDay(for: now) }
                }
                withAnimation(.snappy) { seeWith = picks }
            }
            .environment(store)
        }
        .sheet(item: $phoneEvent) { event in
            CalendarEventSheet(item: event)
                .environment(store)
        }
        .sheet(item: $editorTarget) { target in
            ItemEditorView(target: target, occurrence: editorOccurrence)
                .environment(store)
        }
        .sheet(item: $adding) { start in
            AddView(start: start)
                .environment(store)
        }
        .sheet(item: $answering) { answer in
            AnswerSheet(answer: answer)
                .environment(store)
        }
    }

    /// Month, Week or 3 Day, with the area chips and "👥 See with…" on top.
    @ViewBuilder
    private var calendarBody: some View {
        if !chipAreas.isEmpty || offersSeeWith {
            HStack(spacing: 8) {
                if !chipAreas.isEmpty { areaChips }
                if offersSeeWith { seeWithButton }
                if chipAreas.isEmpty { Spacer(minLength: 0) }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 8)
        }
        if let area = Item.Area(rawValue: shownArea), area != .personal, !store.typedSchedules.isEmpty {
            weekTotalCard(area)
                .padding(.horizontal, 16)
                .padding(.bottom, 8)
        }

        if showsScheduleTip {
            scheduleTip
                .padding(.horizontal, 16)
                .padding(.bottom, 10)
                .transition(.opacity)
        }

        // Week and 3 Day are one timeline that only changes its column width, so
        // switching between them keeps the scroll; Month crossfades in and out.
        ZStack {
            if mode == .month {
                MonthModeView(
                    now: now, grid: $grid, selected: $selected,
                    open: open, new: { adding = AddStart(day: $0) })
                    .transition(.opacity)
            } else {
                DayColumnsView(
                    count: mode == .week ? 7 : 3, firstDay: $selected, now: now,
                    open: open,
                    new: { adding = AddStart(time: $0, minutes: $1) })
                    .transition(.opacity)
            }
        }
    }

    // MARK: See with…

    /// Only once I have friends: nothing to pick otherwise.
    private var offersSeeWith: Bool { friends.isAvailable && !friends.friends.isEmpty }

    private var seeWithButton: some View {
        Button {
            pickingPeople = true
            Haptics.tap()
        } label: {
            Text("👥 See with…")
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
                .padding(.horizontal, 12)
                .frame(height: 34)
                .background(Theme.surface, in: Capsule())
                .overlay(Capsule().strokeBorder(Theme.border))
        }
        .buttonStyle(.plain)
        .fixedSize()
    }

    // MARK: Personal / Work / School

    /// The chips: Personal plus the areas I actually have (a work schedule → 💼 Work only).
    private var chipAreas: [Item.Area] {
        AreaFilter.calendarChips(schedules: store.schedules, items: store.items, areasOn: areasOn)
    }

    /// "" = All. Falls back to All when that area isn't offered any more.
    private var shownArea: String {
        guard let area = Item.Area(rawValue: areaRaw), chipAreas.contains(area) else { return "" }
        return areaRaw
    }

    private var areaChips: some View {
        ChipPicker(
            options: [""] + chipAreas.map(\.rawValue),
            selection: Binding(get: { shownArea }, set: { areaRaw = $0 }),
            label: { raw in
                switch Item.Area(rawValue: raw) {
                case .personal: "🏠 Personal"
                case .work: "💼 Work"
                case .school: "🎓 School"
                case nil: "All"
                }
            })
    }

    /// "💼 34 hours this week · 5 shifts", "Off Wed and Sun. Saturday is an early one." (38.2)
    private func weekTotalCard(_ area: Item.Area) -> some View {
        let weekStart = calendar.dateInterval(of: .weekOfYear, for: selected)?.start ?? selected
        let total = Schedules.weekTotal(store.typedSchedules, area: area, weekStart: weekStart, calendar: calendar)
        let thisWeek = calendar.isDate(weekStart, equalTo: now, toGranularity: .weekOfYear)
        let emoji = area == .school ? "🎓" : "💼"
        let unit = area == .school ? (total.shifts == 1 ? "class" : "classes") : (total.shifts == 1 ? "shift" : "shifts")
        var note = Schedules.offText(total.offWeekdays)
        if let early = total.earlyDay {
            note += (note.isEmpty ? "" : ". ") + "\(early.formatted(.dateTime.weekday(.wide))) is an early one."
        }
        return VStack(alignment: .leading, spacing: 3) {
            Text(total.shifts == 0
                 ? "\(emoji) Nothing \(thisWeek ? "this week" : "that week")"
                 : "\(emoji) \(Schedules.hoursText(total.minutes)) \(thisWeek ? "this week" : "that week") · \(total.shifts) \(unit)")
                .font(.subheadline.weight(.bold))
            if !note.isEmpty, total.shifts > 0 {
                Text(note)
                    .font(.footnote)
                    .foregroundStyle(Theme.secondaryText)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    // MARK: Tip

    /// Not on my first day, not once I have hours, and gone after either button.
    private var showsScheduleTip: Bool {
        guard !scheduleTipSeen, store.schedules.isEmpty,
              let first = TipLog.load().firstSeen else { return false }
        return !calendar.isDate(first, inSameDayAs: now)
    }

    private var scheduleTip: some View {
        TipCard(
            tip: HomeTip(
                feature: .snap,
                title: "Got a work schedule? 📸",
                body: "Send a screenshot of it and I'll put your shifts on here.",
                yes: "Send one", action: .photos),
            onYes: {
                withAnimation { scheduleTipSeen = true }
                AppRouter.shared.capture = CaptureRequest(start: .photos, screen: .calendar)
            },
            onNo: { withAnimation { scheduleTipSeen = true } })
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    // MARK: Header

    /// The same in every view: what I'm looking at, ‹ ›, Today, then the views.
    private var header: some View {
        VStack(spacing: 10) {
            HStack(spacing: 4) {
                Text(title)
                    .font(.title3.weight(.bold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 8)
                Button { step(-1) } label: {
                    Image(systemName: "chevron.left")
                        .font(.body.weight(.semibold))
                        .frame(width: 40, height: 40)
                }
                .accessibilityLabel(mode == .month ? "Previous month" : "Earlier")
                Button { step(1) } label: {
                    Image(systemName: "chevron.right")
                        .font(.body.weight(.semibold))
                        .frame(width: 40, height: 40)
                }
                .accessibilityLabel(mode == .month ? "Next month" : "Later")
                Button { jump(to: now) } label: {
                    Text("Today")
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 14)
                        .frame(minHeight: 36)
                        .background(Theme.primarySoft, in: Capsule())
                        .overlay(Capsule().strokeBorder(Theme.outline))
                        .foregroundStyle(Theme.onPrimarySoft)
                }
            }
            .buttonStyle(.plain)
            .foregroundStyle(Theme.primary)

            if seeing {
                Picker("View", selection: Binding(get: { seeMonth }, set: { month in
                    withAnimation(.easeInOut(duration: 0.25)) {
                        if month {
                            seeMonthShown = MonthGrid(containing: seeDay, calendar: calendar).month
                        } else if !SeeWith.days(from: now, calendar: calendar)
                                    .contains(where: { calendar.isDate($0, inSameDayAs: seeDay) }) {
                            seeDay = calendar.startOfDay(for: now)
                        }
                        seeMonth = month
                    }
                })) {
                    Text("Month").tag(true)
                    Text("Day").tag(false)
                }
                .pickerStyle(.segmented)
            }
            if !seeing {
            Picker("View", selection: Binding(get: { mode.rawValue }, set: { raw in
                guard let new = Mode(rawValue: raw), new != mode else { return }
                // The day and the view change together, in one smooth step.
                withAnimation(.easeInOut(duration: 0.25)) {
                    switched(from: mode, to: new)
                    modeRaw = raw
                }
            })) {
                ForEach(Mode.allCases) { mode in
                    Text(mode.label).tag(mode.rawValue)
                }
            }
            .pickerStyle(.segmented)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 6)
        .padding(.bottom, 8)
        .tourTarget(.calendarHeader)
    }

    /// "December 2026", "Dec 6 – 12", "Today – Fri, Dec 11".
    private var title: String {
        if seeing, seeMonth {
            return seeMonthShown.formatted(.dateTime.month(.wide).year())
        }
        if seeing, seeDays == 2, let next = calendar.date(byAdding: .day, value: 1, to: seeDay) {
            return seeDay.formatted(.dateTime.weekday(.abbreviated).day()) + " – "
                + next.formatted(.dateTime.weekday(.abbreviated).day())
        }
        if seeing {
            return calendar.isDate(seeDay, inSameDayAs: now)
                ? "Today · " + seeDay.formatted(.dateTime.month(.abbreviated).day())
                : seeDay.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
        }
        switch mode {
        case .month:
            return grid.month.formatted(.dateTime.month(.wide).year())
        case .week, .threeDay:
            let last = calendar.date(byAdding: .day, value: mode == .week ? 6 : 2, to: selected) ?? selected
            if mode == .threeDay {
                let first = calendar.isDate(selected, inSameDayAs: now)
                    ? "Today" : selected.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
                return first + " – " + last.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
            }
            let sameMonth = calendar.isDate(selected, equalTo: last, toGranularity: .month)
            return selected.formatted(.dateTime.month(.abbreviated).day()) + " – "
                + (sameMonth ? last.formatted(.dateTime.day()) : last.formatted(.dateTime.month(.abbreviated).day()))
        }
    }

    /// Switching views keeps what I was looking at. 3 Day starts today when today is
    /// in the week I was on, else on the day I picked.
    private func switched(from old: Mode, to new: Mode) {
        switch new {
        case .week:
            selected = CalendarLayout.weekStart(for: selected, calendar: calendar)
        case .threeDay:
            if old == .week, let end = calendar.date(byAdding: .day, value: 7, to: selected),
               now >= selected, now < end {
                selected = calendar.startOfDay(for: now)
            }
        case .month:
            grid = MonthGrid(containing: selected, calendar: calendar)
        }
    }

    /// ‹ ›: a month, a week, or 3 days.
    private func step(_ direction: Int) {
        if seeing, seeMonth {
            // Only the months the shared week touches: this one, maybe the next.
            let days = SeeWith.days(from: now, calendar: calendar)
            let first = MonthGrid(containing: days.first ?? now, calendar: calendar).month
            let last = MonthGrid(containing: days.last ?? now, calendar: calendar).month
            guard let moved = calendar.date(byAdding: .month, value: direction, to: seeMonthShown),
                  moved >= first, moved <= last else { return }
            withAnimation(.snappy) { seeMonthShown = moved }
            Haptics.light()
            return
        }
        if seeing {
            // Friends share the coming week, so ‹ › stays in it.
            let days = SeeWith.days(from: now, calendar: calendar)
            let index = days.firstIndex { calendar.isDate($0, inSameDayAs: seeDay) } ?? 0
            let next = SeeWith.clampedFirst(index + direction, showing: seeDays == 2 ? 2 : 1)
            guard next != index else { return }
            withAnimation(.snappy) { seeDay = days[next] }
            Haptics.light()
            return
        }
        switch mode {
        case .month:
            withAnimation(.snappy) {
                grid = grid.shifted(by: direction, calendar: calendar)
                selected = grid.days.first { calendar.isDate($0, inSameDayAs: now) } ?? grid.month
            }
            Haptics.light()
        case .week: shift(days: 7 * direction)
        case .threeDay: shift(days: 3 * direction)
        }
    }

    private func shift(days: Int) {
        guard let moved = calendar.date(byAdding: .day, value: days, to: selected) else { return }
        withAnimation(.snappy) { selected = moved }
        grid = MonthGrid(containing: moved, calendar: calendar)
        Haptics.light()
    }

    /// "Today": the week view starts at the week's first day, the others at today.
    private func jump(to date: Date) {
        if seeing {
            withAnimation(.snappy) {
                seeDay = calendar.startOfDay(for: date)
                seeMonthShown = MonthGrid(containing: date, calendar: calendar).month
            }
            return
        }
        let day = mode == .week
            ? CalendarLayout.weekStart(for: date, calendar: calendar)
            : calendar.startOfDay(for: date)
        withAnimation(.snappy) {
            grid = MonthGrid(containing: date, calendar: calendar)
            selected = day
        }
    }
}

// MARK: - Month

/// A month at a glance: each day's square shows its main thing as an emoji and a
/// word ("🍝 Maya", small dots for the rest). Tap a day to see (or add to) it; hold a day,
/// or use "On the month" under it, to pick which thing it shows. Swipe sideways for
/// the next or previous month.
private struct MonthModeView: View {
    let now: Date
    @Binding var grid: MonthGrid
    @Binding var selected: Date
    let open: (Item) -> Void
    let new: (Date) -> Void

    @Environment(ItemStore.self) private var store
    @AppStorage(CalendarArea.key) private var areaRaw = ""
    private var monthArea: String { Item.Area(rawValue: areaRaw) == nil ? "" : areaRaw }
    private let calendar = Calendar.current
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 4), count: 7)
    private let dotColumns = Array(repeating: GridItem(.flexible(), spacing: 0), count: 7)
    /// Bumped when I pick a day's main thing, so the squares redraw.
    @State private var pinsChanged = 0
    private let pins = MonthPeek.Pins()
    private let cellHeight: CGFloat = 60

    var body: some View {
        let byDay = grid.itemsByDay(AreaFilter.apply(store.calendarItems(answers: AnswerNeeded.current().map(\.item))
                                                     + habitItems, monthArea), calendar: calendar)
        let dayItems = byDay[selected] ?? []
        let dayHabits = dayItems.filter(MonthPeek.isHabit)
        let dayRows = dayItems.filter { !MonthPeek.isHabit($0) }

        List {
            Section {
                weekdayHeader
                LazyVGrid(columns: look == .dots ? dotColumns : columns, spacing: look == .dots ? 6 : 4) {
                    ForEach(Array(grid.cells.enumerated()), id: \.offset) { _, day in
                        if let day {
                            if look == .dots {
                                dotCell(day, items: byDay[day] ?? [])
                            } else {
                                dayCell(day, items: byDay[day] ?? [])
                            }
                        } else {
                            Color.clear.frame(height: look == .dots ? 44 : cellHeight)
                        }
                    }
                }
                .id(pinsChanged)
                .padding(.bottom, 4)
                .gesture(DragGesture(minimumDistance: 30).onEnded { value in
                    guard abs(value.translation.width) > abs(value.translation.height) else { return }
                    move(by: value.translation.width < 0 ? 1 : -1)
                })
            }
            .listRowBackground(Theme.surface)
            .listRowSeparator(.hidden)

            Section {
                if look == .emoji, dayItems.count > 1 {
                    onTheMonth(dayItems)
                        .listRowBackground(Theme.surface)
                }
                // Habits I show on my calendar: soft, like their bands in Week.
                ForEach(dayHabits) { habit in
                    Text("Usually \(habit.title)\(habitTime(habit))")
                        .font(.subheadline)
                        .foregroundStyle(Theme.secondaryText)
                        .listRowBackground(Theme.surface)
                }
                if dayItems.isEmpty {
                    Text("Nothing planned")
                        .foregroundStyle(Theme.secondaryText)
                        .listRowBackground(Theme.surface)
                }
                ForEach(dayRows) { item in
                    if AnswerNeeded.isStandIn(item) {
                        // Not mine yet: tap to answer (36.1).
                        Button { open(item) } label: {
                            HStack(spacing: 10) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.title).font(.body.weight(.semibold)).foregroundStyle(Theme.text)
                                    Text("⏳ Needs your answer").font(.footnote.weight(.semibold)).foregroundStyle(Theme.primary)
                                }
                                Spacer(minLength: 0)
                                Image(systemName: "chevron.right").font(.footnote.weight(.semibold))
                                    .foregroundStyle(Theme.secondaryText)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.borderless)
                        .listRowBackground(Theme.surface)
                    } else {
                        ItemRowView(item: item, now: now, showsDay: false,
                                    links: PlanLinks.lines(for: item, lists: store.lists, entries: store.entries)) {
                            ItemRowActions.toggleDone(item, store: store)
                        }
                        .itemRowActions(item, store: store) { open(item) }
                    }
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
        let isPast = day < calendar.startOfDay(for: now)
        let peek = MonthPeek.peek(items, pinned: pins.pinned(on: day, calendar: calendar))
        let finished = peek.map { $0.item.status == .done || $0.item.crossedOut == true } ?? false
        // The rest of the day, as quiet dots (up to 3) under the word.
        let rest = items.filter { $0.id != peek?.item.id && $0.status != .done && $0.crossedOut != true }
            .sorted { dotRank($0) < dotRank($1) }

        return Button {
            selected = day
            Haptics.light()
        } label: {
            VStack(spacing: 1) {
                Text(day.formatted(.dateTime.day()))
                    .font(.caption.weight(isToday ? .heavy : .bold))
                    .monospacedDigit()
                    .frame(minWidth: 22, minHeight: 22)
                    .background { if isToday { Circle().fill(Theme.now) } }
                    .foregroundStyle(isToday ? Theme.background : isPast ? Theme.secondaryText : Theme.text)

                if let peek {
                    Text(peek.emoji)
                        .font(.system(size: 16))
                        .saturation(isPast || finished ? 0.7 : 1)
                        .opacity(isPast || finished ? 0.55 : 1)
                    Text(peek.word)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(AnswerNeeded.isStandIn(peek.item) ? Theme.primary : Theme.secondaryText)
                        .strikethrough(peek.item.crossedOut == true)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .minimumScaleFactor(0.85)
                    HStack(spacing: 2) {
                        ForEach(0..<min(rest.count, 3), id: \.self) { index in
                            Circle().fill(dotColor(rest[index])).frame(width: 4, height: 4)
                        }
                    }
                    .frame(height: 4)
                    .opacity(isPast ? 0.55 : 1)
                }
                Spacer(minLength: 0)
            }
            .padding(.top, 4)
            .padding(.horizontal, 1)
            .frame(maxWidth: .infinity, minHeight: cellHeight, maxHeight: cellHeight)
            // No boxes: only the day I'm looking at gets a soft square behind it.
            .background {
                if isSelected && !isToday {
                    RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.primarySoft.opacity(0.45))
                } else if isSelected {
                    RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.primary.opacity(0.5), lineWidth: 1.5)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .contextMenu {
            if items.count > 1 { pickMenu(items, on: day) }
        }
        .accessibilityLabel(accessibilityLabel(day, peek: peek))
    }

    /// The original look (Settings › Calendars › Month shows › Dots): the number in a
    /// circle and a dot per thing, up to 3.
    private func dotCell(_ day: Date, items: [Item]) -> some View {
        let isSelected = day == selected
        let isToday = calendar.isDate(day, inSameDayAs: now)
        let pending = items.filter { $0.status != .done && $0.crossedOut != true }
            .sorted { dotRank($0) < dotRank($1) }

        return Button {
            selected = day
            Haptics.light()
        } label: {
            VStack(spacing: 3) {
                Text(day.formatted(.dateTime.day()))
                    .font(.callout.weight(isToday || isSelected ? .bold : .regular))
                    .monospacedDigit()
                    .frame(width: 32, height: 32)
                    // Today is always the filled red circle; the picked day is just a ring.
                    .background {
                        if isToday { Circle().fill(Theme.now) }
                        if isSelected {
                            Circle().strokeBorder(Theme.primary, lineWidth: 2)
                                .padding(isToday ? -3 : 0)
                        }
                    }
                    .foregroundStyle(isToday ? Theme.background : Theme.text)

                HStack(spacing: 3) {
                    ForEach(0..<min(pending.count, 3), id: \.self) { index in
                        if AnswerNeeded.isStandIn(pending[index]) {
                            // Not answered yet: an empty ring, like the outline in Week.
                            Circle().strokeBorder(Theme.primary, lineWidth: 1.2).frame(width: 5, height: 5)
                        } else {
                            Circle()
                                .fill(dotColor(pending[index]))
                                .frame(width: 5, height: 5)
                        }
                    }
                }
                .frame(height: 5)
            }
            .frame(maxWidth: .infinity, minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(dotsLabel(day, count: pending.count))
    }

    @AppStorage(Areas.enabledKey) private var areasOn = false
    @AppStorage(MonthLook.key) private var lookRaw = MonthLook.emoji.rawValue
    private var look: MonthLook { MonthLook(rawValue: lookRaw) ?? .emoji }

    /// Plans first, then work and school, then the rest.
    private func dotRank(_ item: Item) -> Int {
        if item.kind == .plan { return 0 }
        return isWorkOrSchool(item) ? 1 : 2
    }

    private func isWorkOrSchool(_ item: Item) -> Bool {
        areasOn && (item.area == .work || item.area == .school)
    }

    /// One dot per thing (up to 3): plans in my color, work and school in the theme's
    /// second color, to-dos quiet. How many shows how busy the day is.
    private func dotColor(_ item: Item) -> Color {
        if isWorkOrSchool(item) { return Theme.onComplementary }
        return item.kind == .plan ? Theme.primary : Theme.secondaryText.opacity(0.6)
    }

    private func dotsLabel(_ day: Date, count: Int) -> String {
        let name = day.formatted(.dateTime.weekday(.wide).month(.wide).day())
        switch count {
        case 0: return name
        case 1: return "\(name), 1 thing"
        default: return "\(name), \(count) things"
        }
    }

    /// "On the month: 🍝 Maya", with a menu to show something else on this day's square.
    private func onTheMonth(_ items: [Item]) -> some View {
        let peek = MonthPeek.peek(items, pinned: pins.pinned(on: selected, calendar: calendar))
        return Menu {
            pickMenu(items, on: selected)
        } label: {
            HStack(spacing: 8) {
                Text("On the month")
                    .foregroundStyle(Theme.text)
                Spacer(minLength: 0)
                if let peek {
                    Text("\(peek.emoji) \(peek.word)")
                        .foregroundStyle(Theme.secondaryText)
                }
                Image(systemName: "chevron.up.chevron.down")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Theme.secondaryText)
            }
            .contentShape(Rectangle())
        }
        .id(pinsChanged)
        .accessibilityHint("Picks what this day's square shows in Month")
    }

    /// One choice per thing on the day, plus going back to wait.'s pick.
    @ViewBuilder
    private func pickMenu(_ items: [Item], on day: Date) -> some View {
        let pinned = pins.pinned(on: day, calendar: calendar)
        let shown = MonthPeek.pick(items, pinned: pinned)
        Section("Show on the month") {
            ForEach(items) { item in
                Button {
                    pins.pin(item.id, on: day, calendar: calendar)
                    pinsChanged += 1
                    Haptics.light()
                } label: {
                    if item.id == shown?.id {
                        Label("\(MonthPeek.emoji(for: item)) \(item.title)", systemImage: "checkmark")
                    } else {
                        Text("\(MonthPeek.emoji(for: item)) \(item.title)")
                    }
                }
            }
        }
        if pinned != nil {
            Button {
                pins.pin(nil, on: day, calendar: calendar)
                pinsChanged += 1
            } label: {
                Label("Let wait. pick", systemImage: "sparkles")
            }
        }
    }

    /// Usual times of habits with "Show on my calendar" on, for the month on screen, and of
    /// habits in a running challenge (always, with a 🏆, on the challenge's days).
    private var habitItems: [Item] {
        guard let first = grid.days.first, let last = grid.days.last,
              let end = calendar.date(byAdding: .day, value: 1, to: last) else { return [] }
        let challenges = Challenges.shared
        let always = challenges.calendarHabitIds()
        let onCalendar = Set(store.habits.filter { $0.onCalendar == true }.map(\.id))
        let usuals = Habits.usualTimes(store.habits, from: first, to: end, calendar: calendar, always: always).compactMap { usual -> Habits.Usual? in
            var usual = usual
            if challenges.calendarHabitIds(on: Habits.dayKey(usual.start, calendar: calendar)).contains(usual.habitId) {
                usual.emoji = "🏆"
            } else if !onCalendar.contains(usual.habitId) {
                return nil
            }
            return usual
        }
        return MonthPeek.habitItems(usuals)
    }

    /// " · 6 – 7 PM".
    private func habitTime(_ habit: Item) -> String {
        guard let start = habit.startAt, let end = habit.endAt else { return "" }
        return " · " + AddDraft.spanLabel(start, end, calendar: calendar)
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

    private func accessibilityLabel(_ day: Date, peek: MonthPeek.Peek?) -> String {
        let name = day.formatted(.dateTime.weekday(.wide).month(.wide).day())
        guard let peek else { return name }
        switch peek.more {
        case 0: return "\(name), \(peek.item.title)"
        case 1: return "\(name), \(peek.item.title) and 1 more thing"
        default: return "\(name), \(peek.item.title) and \(peek.more) more things"
        }
    }
}

// MARK: - Week and 3 Day

/// How far the timeline has scrolled down, for the pinned date row. Its own
/// object so only the pinned parts redraw while scrolling.
@Observable
private final class ScrollTracker {
    var y: CGFloat = 0
}

/// What the day columns need, worked out once instead of for every column on every
/// scroll step: my items with repeats laid out ahead (expensive), and each day's
/// layout. Starts over whenever my items or my day's hours change.
private final class DayCache {
    private var items: [Item] = []
    private var answers: [Item] = []
    private var dayStart = -1
    private var area = ""
    private var loaded = false
    /// The phone's calendar, read again (CalendarService.version).
    private var phoneVersion = -1
    private(set) var source: [Item] = []
    private var days: [Date: CalendarLayout.Day] = [:]
    /// How I plan, read once per update (work bands depend on it).
    var planning: SetupAnswers.Planning = .inBetween

    func refresh(_ store: ItemStore, dayStart: Int, answers: [Item], area: String = "") {
        let items = store.items
        let version = CalendarService.shared.version
        guard !loaded || items != self.items || answers != self.answers || dayStart != self.dayStart
                || version != phoneVersion || area != self.area else { return }
        loaded = true
        self.area = area
        self.items = items
        self.answers = answers
        phoneVersion = version
        self.dayStart = dayStart
        source = AreaFilter.apply(store.calendarItems(answers: answers), area)
        days = [:]
    }

    func layout(_ day: Date, calendar: Calendar) -> CalendarLayout.Day {
        if let cached = days[day] { return cached }
        let laidOut = CalendarLayout.layout(source, on: day, calendar: calendar, untimedAt: dayStart)
        days[day] = laidOut
        return laidOut
    }

    /// About a year each way from today, made once a day.
    private static var allDays: (today: Date, days: [Date])?

    static func allDays(around today: Date, calendar: Calendar) -> [Date] {
        if let cached = allDays, cached.today == today { return cached.days }
        let days = (-370...370).compactMap { calendar.date(byAdding: .day, value: $0, to: today) }
        allDays = (today, days)
        return days
    }
}

/// Keeps a view at the top of the timeline while the hours scroll under it.
private struct Pinned: ViewModifier {
    let tracker: ScrollTracker

    func body(content: Content) -> some View {
        content.offset(y: max(0, -tracker.y))
    }
}

/// Days side by side on an hour timeline, flowing sideways one day at a time
/// (snapping to day edges): all-day things on top, timed things as blocks, a
/// line at the current time. Pinch to fit the whole day or spread it out; tap an
/// empty spot to add a plan there.
private struct DayColumnsView: View {
    /// Days on screen at once: 7 (Week) or 3.
    let count: Int
    /// The first day on screen. Changes as I scroll; set it to move.
    @Binding var firstDay: Date
    let now: Date
    let open: (Item) -> Void
    /// A new plan at a time; with a length when I drew it.
    let new: (Date, Int?) -> Void

    @Environment(ItemStore.self) private var store
    @AppStorage("calendarHourHeight") private var savedHourHeight: Double = 52
    /// Zoomed all the way out: the whole day fits, and stays fitted.
    @AppStorage("calendarFitsDay") private var fitsDay = false
    /// "Pinch to fit your whole day", until I've pinched once.
    @AppStorage("calendarPinchHintSeen") private var pinchHintSeen = false
    /// "Tap an empty spot to add something", until I've done it once.
    @AppStorage("calendarTapHintSeen") private var tapHintSeen = false
    /// Hints fade on their own after a few seconds, and come back next time till I've done the thing.
    @State private var hintFaded = false
    /// "My hours": my main hours (9-5, or from my work hours) fill the screen.
    @AppStorage("calendarMyHours") private var myHoursOn = false
    /// Hours I picked myself; -1 = from my work or school hours.
    @AppStorage("calendarMyHoursStart") private var myHoursStart = -1
    @AppStorage("calendarMyHoursEnd") private var myHoursEnd = -1
    @State private var editingHours = false
    @State private var hourHeight: CGFloat = 52
    @State private var pinch: Pinch?
    /// True only while two fingers are down. Resets itself even when iOS cancels the
    /// pinch (fingers lifted unevenly), so the timeline never stays stuck unscrollable.
    @GestureState private var pinching = false
    /// A finger is holding an event or an empty spot (the hold fired). Scrolling waits.
    @State private var holding = false
    /// A finger is on a stretch dot. Resets itself like `pinching`.
    @GestureState private var stretching = false
    /// When a hold last ended: the tap that comes with lifting the finger doesn't open anything.
    @State private var heldUntil = Date.distantPast
    /// The event being moved or stretched, while it is.
    @State private var drag: BlockDrag?
    /// The event showing its dots (after holding it): drag them to change its length.
    @State private var selectedId: String?
    /// A new event being drawn on an empty spot.
    @State private var drawing: Drawing?
    /// A repeating event was dropped: just this one, or all of them?
    @State private var pendingMove: PendingMove?
    /// The last change, for Undo.
    @State private var undo: UndoMove?
    @State private var visible: Date?
    /// The up-down scroll, read and set exactly (iOS 18).
    @State private var vertical = ScrollPosition(edge: .top)
    @State private var tracker = ScrollTracker()
    @State private var cache = DayCache()
    /// Sideways scrolling in progress: the header waits until it settles.
    @State private var scrolling = false
    /// Hidden for the moment it takes to scroll to the right hour, so it never jumps.
    @State private var positioned = false
    @AppStorage(Areas.enabledKey) private var areasOn = false
    @AppStorage(CalendarArea.key) private var areaRaw = ""
    /// The area picked in the header ("" = all); the header falls back to All by itself.
    private var shownArea: String { Item.Area(rawValue: areaRaw) == nil ? "" : areaRaw }
    /// About a year each way from today, built once.
    @State private var allDays: [Date]

    private let calendar = Calendar.current
    private let gutter: CGFloat = 40
    private static let maxHourHeight: CGFloat = 120

    init(count: Int, firstDay: Binding<Date>, now: Date, open: @escaping (Item) -> Void,
         new: @escaping (Date, Int?) -> Void) {
        self.count = count
        _firstDay = firstDay
        self.now = now
        self.open = open
        self.new = new
        _visible = State(initialValue: firstDay.wrappedValue)
        _allDays = State(initialValue: DayCache.allDays(
            around: Calendar.current.startOfDay(for: now), calendar: .current))
    }

    private var compact: Bool { count > 3 }

    /// Where a pinch started: the time under my fingers stays under them.
    private struct Pinch {
        let baseHeight: CGFloat
        /// Hours after midnight under the fingers.
        let hours: CGFloat
        /// Fingers' height in the visible area.
        let y: CGFloat
        /// The first day on screen when it started: two fingers mustn't move the days.
        let day: Date?
    }

    var body: some View {
        GeometryReader { geometry in
            let columnWidth = max((geometry.size.width - gutter) / CGFloat(count), 24)
            let dayStart = store.dayHours().start
            let _ = cache.refresh(store, dayStart: dayStart, answers: AnswerNeeded.current().map(\.item), area: shownArea)
            let _ = { cache.planning = SetupAnswers.current().planning }()
            let showsAllDay = hasAllDay
            let headerHeight: CGFloat = showsAllDay ? 92 : 52
            let viewport = geometry.size.height
            let fitHeight = max((viewport - headerHeight - 1) / 24, 8)

            ScrollView(.vertical) {
                HStack(alignment: .top, spacing: 0) {
                    hourGutter(headerHeight: headerHeight, fitHeight: fitHeight)
                    ScrollView(.horizontal, showsIndicators: false) {
                        LazyHStack(spacing: 0) {
                            ForEach(allDays, id: \.self) { day in
                                column(day, width: columnWidth, headerHeight: headerHeight, showsAllDay: showsAllDay,
                                       dayStart: dayStart)
                                    .id(day)
                                    // The day an event is dragged from draws on top, so it can cross into others.
                                    .zIndex(drag.map { calendar.isDate($0.day, inSameDayAs: day) } == true ? 1 : 0)
                            }
                        }
                        .scrollTargetLayout()
                    }
                    .scrollTargetBehavior(.viewAligned)
                    .scrollPosition(id: $visible, anchor: .leading)
                    .onScrollPhaseChange { _, phase in
                        scrolling = phase != .idle
                        if phase == .idle, let day = visible, day != firstDay { firstDay = day }
                    }
                    .scrollDisabled(pinching || holding || stretching)
                }
            }
            .scrollPosition($vertical)
            .scrollDisabled(pinching || holding || stretching)
            .onScrollGeometryChange(for: CGFloat.self) { geometry in
                geometry.contentOffset.y + geometry.contentInsets.top
            } action: { _, scrolled in
                tracker.y = -scrolled
            }
            .opacity(positioned ? 1 : 0)
            .onAppear {
                hourHeight = fitsDay ? fitHeight : min(max(CGFloat(savedHourHeight), fitHeight), Self.maxHourHeight)
                if myHoursOn {
                    showMyHours(viewport: viewport, headerHeight: headerHeight, fitHeight: fitHeight)
                } else if fitsDay {
                    vertical.scrollTo(edge: .top)
                } else {
                    let hour = CGFloat(max(calendar.component(.hour, from: now) - 1, 0))
                    vertical.scrollTo(y: hour * hourHeight)
                }
                DispatchQueue.main.async {
                    withAnimation(.easeOut(duration: 0.15)) { positioned = true }
                }
            }
            .onChange(of: fitHeight) { _, height in
                // The space changed (the trip strip came or went): stay fitted.
                if fitsDay && pinch == nil { hourHeight = height }
                if hourHeight < height { hourHeight = height }
                if myHoursOn && pinch == nil {
                    showMyHours(viewport: viewport, headerHeight: headerHeight, fitHeight: height)
                }
            }
            .onChange(of: pinching) { _, isPinching in
                // Fingers up, whether the pinch ended or iOS cancelled it: settle.
                if !isPinching { endPinch(fitHeight: fitHeight) }
            }
            .onChange(of: myHoursKey) {
                if myHoursOn { showMyHours(viewport: viewport, headerHeight: headerHeight, fitHeight: fitHeight) }
            }
            // On the whole area (not the scroll view), so the fingers' position is on screen.
            .contentShape(Rectangle())
            .simultaneousGesture(
                MagnifyGesture()
                    .updating($pinching) { _, isPinching, _ in isPinching = true }
                    .onChanged { value in
                        if pinch == nil {
                            let y = value.startLocation.y
                            let hours = (y - tracker.y - headerHeight) / hourHeight
                            pinch = Pinch(baseHeight: hourHeight, hours: min(max(hours, 0), 24), y: y, day: visible)
                        }
                        guard let pinch else { return }
                        let height = min(max(pinch.baseHeight * value.magnification, fitHeight), Self.maxHourHeight)
                        hourHeight = height
                        // Keep the time under the fingers where it was, and the days where they were.
                        vertical.scrollTo(y: max(headerHeight + pinch.hours * height - pinch.y, 0))
                        if visible != pinch.day { visible = pinch.day }
                    }
                    .onEnded { _ in endPinch(fitHeight: fitHeight) }
            )
            .sheet(isPresented: $editingHours) {
                MyHoursSheet(hours: myHours) { picked in
                    myHoursStart = picked.start
                    myHoursEnd = picked.end
                    myHoursOn = true
                }
                .presentationDetents([.height(320)])
            }
        }
        .overlay(alignment: .bottom) {
            if let hint, !hintFaded {
                Button {
                    withAnimation {
                        if pinchHintSeen { tapHintSeen = true } else { pinchHintSeen = true }
                    }
                } label: {
                    Label(hint.text, systemImage: hint.symbol)
                        .font(.footnote.weight(.semibold))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background(Theme.surface, in: Capsule())
                        .overlay(Capsule().strokeBorder(Theme.inputBorder))
                        .foregroundStyle(Theme.text)
                        .shadow(color: .black.opacity(0.15), radius: 8, y: 2)
                }
                .buttonStyle(.plain)
                .padding(.bottom, 110)
                .accessibilityHint("Dismisses this tip")
                .transition(.opacity)
            }
        }
        .task {
            try? await Task.sleep(for: .seconds(6))
            withAnimation(.easeOut(duration: 0.8)) { hintFaded = true }
        }
        .overlay(alignment: .bottom) {
            if let undo {
                undoToast(undo)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 100)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .task(id: undo?.id) {
            guard let id = undo?.id else { return }
            try? await Task.sleep(for: .seconds(6))
            if undo?.id == id { withAnimation { undo = nil } }
        }
        .onChange(of: stretching) { _, isStretching in
            // Lifted or cancelled: whatever was in progress is over (onEnded already saved it).
            if !isStretching { drag = nil }
        }
        .confirmationDialog("This repeats. Move…", isPresented: Binding(
            get: { pendingMove != nil }, set: { if !$0 { pendingMove = nil } }), titleVisibility: .visible) {
            Button("Just this one") { if let pendingMove { moveJustThisOne(pendingMove) } }
            Button("All of them") { if let pendingMove { moveAll(pendingMove) } }
            Button("Cancel", role: .cancel) { pendingMove = nil }
        }
        .onChange(of: visible) { _, day in
            if !scrolling, let day, day != firstDay { firstDay = day }
        }
        .onChange(of: firstDay) { _, day in
            if visible != day { withAnimation(.snappy) { visible = day } }
        }
    }

    /// My hours: the ones I picked, else from my work or school hours, else 9-5.
    private var myHours: MyHours {
        if myHoursStart >= 0, myHoursEnd > myHoursStart { return MyHours.clamped(start: myHoursStart, end: myHoursEnd) }
        return MyHours.from(store.schedules)
    }

    private var myHoursKey: String { "\(myHoursOn)-\(myHours.start)-\(myHours.end)" }

    /// Fits my hours to the screen, with the first one right under the day names.
    private func showMyHours(viewport: CGFloat, headerHeight: CGFloat, fitHeight: CGFloat) {
        let hours = myHours
        let height = min(max(hours.hourHeight(fitting: viewport - headerHeight), fitHeight), Self.maxHourHeight)
        hourHeight = height
        fitsDay = false
        vertical.scrollTo(y: CGFloat(hours.start) * height)
    }

    /// Once: the pinch's zoom stays, and scrolling works again.
    private func endPinch(fitHeight: CGFloat) {
        guard pinch != nil else { return }
        if let day = pinch?.day, visible != day { visible = day }
        pinch = nil
        pinchHintSeen = true
        myHoursOn = false  // zoomed by hand: my own zoom now
        fitsDay = hourHeight <= fitHeight + 0.5
        if !fitsDay { savedHourHeight = Double(hourHeight) }
    }

    /// One hint at a time: pinching first, then tapping to add.
    private var hint: (text: String, symbol: String)? {
        if !pinchHintSeen { return ("Pinch to fit your whole day, or spread it out", "arrow.up.and.down") }
        if !tapHintSeen { return ("Tap an empty spot to add something", "hand.tap") }
        return nil
    }

    /// Any trips or multi-day things around what's on screen (keeps the strip
    /// from popping in and out while scrolling).
    private var hasAllDay: Bool {
        let from = calendar.date(byAdding: .day, value: -14, to: firstDay) ?? firstDay
        let to = calendar.date(byAdding: .day, value: count + 14, to: firstDay) ?? firstDay
        return cache.source.contains { item in
            guard item.showsOnCalendar, CalendarLayout.isAllDay(item),
                  let span = item.daySpan(in: calendar) else { return false }
            return span.last >= from && span.first <= to
        }
    }

    // MARK: Pieces

    private func hourGutter(headerHeight: CGFloat, fitHeight: CGFloat) -> some View {
        let showsEveryHour = hourHeight >= 26
        return ZStack(alignment: .top) {
            VStack(spacing: 0) {
                Color.clear.frame(height: headerHeight)
                ForEach(0..<24, id: \.self) { hour in
                    Text(hour == 0 || (!showsEveryHour && hour % 2 == 1)
                         ? "" : Rhythm.clock(hour * 60).replacingOccurrences(of: " ", with: "\u{2009}"))
                        .font(.system(size: 9, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(Theme.secondaryText)
                        .frame(width: gutter - 4, height: hourHeight, alignment: .topTrailing)
                        .offset(y: -6)
                        .id(hour)
                }
            }
            // Pinned corner: fit-the-day / zoom-in button.
            VStack {
                Menu {
                    Button {
                        withAnimation(.snappy) {
                            myHoursOn = false
                            fitsDay = true
                            hourHeight = fitHeight
                        }
                        vertical.scrollTo(edge: .top)
                        Haptics.light()
                    } label: {
                        Label("Whole day", systemImage: "rectangle.compress.vertical")
                    }
                    Button {
                        withAnimation(.snappy) { myHoursOn = true }
                        Haptics.light()
                    } label: {
                        Label("My hours · \(myHours.label)", systemImage: "clock")
                    }
                    Button {
                        editingHours = true
                    } label: {
                        Label("Change my hours…", systemImage: "slider.horizontal.3")
                    }
                } label: {
                    Image(systemName: myHoursOn ? "clock" : (fitsDay ? "rectangle.compress.vertical" : "rectangle.expand.vertical"))
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Theme.primary)
                        .frame(width: 32, height: 32)
                }
                .accessibilityLabel("Zoom: whole day or my hours")
                Spacer(minLength: 0)
            }
            .frame(width: gutter, height: headerHeight)
            .background(Theme.background)
            .modifier(Pinned(tracker: tracker))
        }
        .frame(width: gutter)
    }

    private func column(
        _ day: Date, width: CGFloat, headerHeight: CGFloat, showsAllDay: Bool, dayStart: Int
    ) -> some View {
        let laidOut = cache.layout(day, calendar: calendar)
        let isToday = calendar.isDate(day, inSameDayAs: now)
        return ZStack(alignment: .top) {
            VStack(spacing: 0) {
                Color.clear.frame(height: headerHeight)
                timeline(laidOut, width: width)
                    // Top-left: nothing wider than the day (like the time label while dragging) can shift it.
                    .frame(width: width, height: hourHeight * 24, alignment: .topLeading)
                    // Today's column is softly tinted, so it stands out while scrolling.
                    .background(isToday ? Theme.primarySoft.opacity(0.35) : Color.clear)
            }
            VStack(spacing: 4) {
                dayHeader(day)
                if showsAllDay { allDay(laidOut) }
                Spacer(minLength: 0)
            }
            .frame(width: width, height: headerHeight)
            .background(Theme.background)
            .overlay(alignment: .bottom) { Rectangle().fill(Theme.border.opacity(0.6)).frame(height: 0.5) }
            .modifier(Pinned(tracker: tracker))
        }
        .frame(width: width)
        .overlay(alignment: .leading) {
            Rectangle().fill(Theme.border.opacity(0.45)).frame(width: 0.5)
        }
    }

    private func dayHeader(_ day: Date) -> some View {
        let isToday = calendar.isDate(day, inSameDayAs: now)
        return VStack(spacing: 2) {
            Text(day.formatted(.dateTime.weekday(compact ? .narrow : .abbreviated)))
                .font(.caption2.weight(isToday ? .heavy : .semibold))
                .foregroundStyle(isToday ? Theme.now : Theme.secondaryText)
            // Today: a filled red circle, like the "now" line, never mistaken for a picked day.
            Text(day.formatted(.dateTime.day()))
                .font(.callout.weight(isToday ? .bold : .regular))
                .monospacedDigit()
                .frame(width: 30, height: 30)
                .background { if isToday { Circle().fill(Theme.now) } }
                .foregroundStyle(isToday ? Theme.background : Theme.text)
                // 🏆 A challenge runs this day (always shown, whatever the habit's calendar setting).
                .overlay(alignment: .topTrailing) {
                    if let tag = Challenges.shared.calendarTag(on: Habits.dayKey(day, calendar: calendar)) {
                        Text(tag.done ? "✓" : "🏆")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(Theme.primary)
                            .offset(x: 9, y: -3)
                            .accessibilityLabel(tag.done ? "\(tag.title) logged" : "\(tag.title) challenge day")
                    }
                }
        }
        .padding(.top, 4)
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
        .onTapGesture { new(defaultTime(on: day), nil) }
        .accessibilityLabel(day.formatted(.dateTime.weekday(.wide).month(.wide).day()))
    }

    private func allDay(_ day: CalendarLayout.Day) -> some View {
        VStack(spacing: 2) {
            ForEach(day.allDay.prefix(day.allDay.count > 2 ? 1 : 2)) { item in
                Button { open(item) } label: {
                    let phoneColor = CalendarService.shared.color(of: item).map { Color(hex: $0) }
                    let pending = AnswerNeeded.isStandIn(item)
                    let crossed = item.crossedOut == true
                    // A to-do with a day but no time (49.4): a little circle to show it's one.
                    let mark = pending ? "⏳ " : CalendarLayout.isDayTodo(item) ? (item.status == .done ? "✓ " : "○ ") : ""
                    Text(mark + item.title)
                        .font(.system(size: compact ? 9 : 11, weight: .semibold))
                        .strikethrough(crossed)
                        .lineLimit(1)
                        .padding(.horizontal, 4)
                        .padding(.vertical, 2)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.leading, phoneColor == nil ? 0 : 3)
                        // From the phone's calendar: its color as a stripe, like the event blocks.
                        .background(alignment: .leading) {
                            if let phoneColor {
                                UnevenRoundedRectangle(topLeadingRadius: 4, bottomLeadingRadius: 4)
                                    .fill(phoneColor).frame(width: 3)
                            }
                        }
                        .background(pending ? Theme.background : crossed ? Theme.surfaceSecondary
                                    : phoneColor != nil ? Theme.surface : (item.kind == .plan ? Theme.primary : Theme.primarySoft),
                                    in: RoundedRectangle(cornerRadius: 4))
                        .overlay { if pending { RoundedRectangle(cornerRadius: 4).strokeBorder(Theme.primary, lineWidth: 1.5) } }
                        .overlay { if item.firmness == .tentative && !crossed && !pending { MaybeStripes().clipShape(RoundedRectangle(cornerRadius: 4)) } }
                        .foregroundStyle(pending || crossed || phoneColor != nil ? Theme.text
                                         : (item.kind == .plan ? Theme.onPrimary : Theme.text))
                        .opacity(item.status == .done ? 0.5 : crossed ? 0.55 : 1)
                }
                .buttonStyle(.plain)
            }
            if day.allDay.count > 2 {
                Text("+\(day.allDay.count - 1) more")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(Theme.secondaryText)
                    .frame(height: 16)
            }
        }
        .padding(.horizontal, 2)
        .frame(height: 36, alignment: .top)
    }

    private func timeline(_ day: CalendarLayout.Day, width: CGFloat) -> some View {
        ZStack(alignment: .topLeading) {
            // Hour lines.
            VStack(spacing: 0) {
                ForEach(0..<24, id: \.self) { _ in
                    Rectangle()
                        .fill(Theme.border.opacity(0.45))
                        .frame(height: 0.5)
                        .frame(maxHeight: .infinity, alignment: .top)
                }
            }

            workBands(day.date, width: width)
            habitBands(day.date, width: width)

            // Tap an empty spot: a new plan at that half hour. Hold and drag: draw one.
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture { location in
                    guard Date() > heldUntil else { return }
                    if selectedId != nil { withAnimation(.snappy) { selectedId = nil }; return }
                    let minutes = Int(location.y / hourHeight * 60) / 30 * 30
                    if let moment = calendar.date(byAdding: .minute, value: min(minutes, 23 * 60 + 30), to: day.date) {
                        tapHintSeen = true
                        new(moment, nil)
                    }
                }
                .gesture(drawGesture(on: day.date))

            if let drawing, calendar.isDate(drawing.day, inSameDayAs: day.date) {
                drawnPreview(drawing, width: width)
            }

            ForEach(day.blocks) { block in
                blockLayer(block, day: day.date, width: width)
            }

            diaryBlocks(day.date, width: width)

            if calendar.isDate(day.date, inSameDayAs: now) {
                let minute = calendar.component(.hour, from: now) * 60 + calendar.component(.minute, from: now)
                HStack(spacing: 0) {
                    Circle().fill(Theme.now).frame(width: 8, height: 8)
                    Rectangle().fill(Theme.now).frame(height: 1.5)
                }
                .frame(width: width)
                .offset(y: CGFloat(minute) / 60 * hourHeight - 4)
                .allowsHitTesting(false)
            }
        }
    }

    // MARK: Moving, stretching and drawing

    private struct BlockDrag {
        enum Kind { case move, stretch(CalendarDrag.Edge) }
        let block: CalendarLayout.Block
        let day: Date
        let kind: Kind
        var translation: CGSize = .zero

        var isMove: Bool {
            if case .move = kind { return true }
            return false
        }
    }

    private struct Drawing {
        let day: Date
        var from: Double
        var to: Double
    }

    private struct PendingMove {
        let item: Item
        let block: CalendarLayout.Block
        let day: Date
        let days: Int
        let minutes: Int
    }

    private struct UndoMove {
        let id = UUID()
        let message: String
        /// Put back as they were.
        let restore: [Item]
        /// Take away (made by the move).
        let remove: [Item]
    }

    /// Where a block is drawn right now: where it is, or where it would land.
    private func placement(of block: CalendarLayout.Block, day: Date, width: CGFloat) -> (x: CGFloat, start: Int, end: Int) {
        let columnWidth = width / CGFloat(block.columns)
        var x = columnWidth * CGFloat(block.column)
        var start = block.start, end = block.end
        if let drag, drag.block.id == block.id, calendar.isDate(drag.day, inSameDayAs: day) {
            let minutes = CalendarDrag.snapped(Double(drag.translation.height / hourHeight * 60))
            switch drag.kind {
            case .move:
                let length = max(block.end - block.start, CalendarDrag.snap)
                start = CalendarDrag.landing(start: block.start, length: length, minutes: minutes)
                end = start + length
                x += CGFloat(CalendarDrag.days(Double(drag.translation.width), columnWidth: Double(width))) * width
            case .stretch(.start):
                start = min(max(block.start + minutes, 0), block.end - CalendarDrag.shortest)
            case .stretch(.end):
                end = max(min(block.end + minutes, CalendarDrag.dayMinutes), block.start + CalendarDrag.shortest)
            }
        }
        return (x, start, end)
    }

    @ViewBuilder
    private func blockLayer(_ block: CalendarLayout.Block, day: Date, width: CGFloat) -> some View {
        let inset = workInset(block, day: day, width: width)
        let columnWidth = (width - inset) / CGFloat(block.columns)
        let blockWidth = max(columnWidth - 2, 8)
        let isDragged = drag.map { $0.block.id == block.id && calendar.isDate($0.day, inSameDayAs: day) } ?? false
        let isMoving = isDragged && drag?.isMove == true
        let isSelected = selectedId == block.id
        let spot = placement(of: block, day: day, width: width)
        let height = max(CGFloat(spot.end - spot.start) / 60 * hourHeight - 1, 12)

        if isMoving {
            // Where it was.
            RoundedRectangle(cornerRadius: 6)
                .strokeBorder(Theme.primary, style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                .frame(width: blockWidth, height: max(CGFloat(block.end - block.start) / 60 * hourHeight - 1, 12))
                .offset(x: columnWidth * CGFloat(block.column) + 1, y: CGFloat(block.start) / 60 * hourHeight)
                .allowsHitTesting(false)
        }
        BlockView(block: block, compact: compact, areasOn: areasOn, hourHeight: hourHeight)
            .frame(width: blockWidth, height: height)
            .overlay {
                if isSelected || isDragged {
                    RoundedRectangle(cornerRadius: 6).strokeBorder(Theme.background, lineWidth: 2)
                }
            }
            .overlay(alignment: .top) { if isSelected && canStretch(block) { stretchDot(block, day: day, edge: .start) } }
            .overlay(alignment: .bottom) { if isSelected && canStretch(block) { stretchDot(block, day: day, edge: .end) } }
            // On top, as an overlay so it never takes up room (it's wider than a day in Week).
            .overlay(alignment: .top) {
                if isDragged {
                    dragLabel(block, day: day, start: spot.start, end: spot.end, width: width)
                        .offset(y: -28)
                        .allowsHitTesting(false)
                }
            }
            .scaleEffect(isMoving ? 1.04 : 1)
            .shadow(color: .black.opacity(isMoving ? 0.3 : 0), radius: 10, y: 6)
            .offset(x: spot.x + inset + 1, y: CGFloat(spot.start) / 60 * hourHeight)
            // Glides from one 15-minute spot (or day) to the next instead of jumping.
            .animation(.snappy(duration: 0.18), value: spot.x)
            .animation(.snappy(duration: 0.18), value: spot.start)
            .animation(.snappy(duration: 0.18), value: spot.end)
            .onTapGesture {
                guard Date() > heldUntil else { return }
                selectedId = nil
                open(block.item)
            }
            .gesture(moveGesture(block, day: day, width: width))
    }

    /// Only real times stretch; a copy of a later repeat doesn't.
    private func canStretch(_ block: CalendarLayout.Block) -> Bool {
        block.item.timePrecision == .exact && !Repeats.isProjection(block.item) && block.item.repeatRule == nil
            && !CalendarMirror.isEvent(block.item) && !AnswerNeeded.isStandIn(block.item)
    }

    private func stretchDot(_ block: CalendarLayout.Block, day: Date, edge: CalendarDrag.Edge) -> some View {
        Circle()
            .fill(Theme.background)
            .overlay(Circle().strokeBorder(Theme.primary, lineWidth: 2))
            .frame(width: 12, height: 12)
            .frame(width: 36, height: 28)  // easy to grab
            .contentShape(Rectangle())
            .offset(y: edge == .start ? -14 : 14)
            .gesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .global)
                    .updating($stretching) { _, state, _ in state = true }
                    .onChanged { value in
                        if drag == nil { drag = BlockDrag(block: block, day: day, kind: .stretch(edge)) }
                        drag?.translation = value.translation
                    }
                    .onEnded { value in
                        let minutes = CalendarDrag.snapped(Double(value.translation.height / hourHeight * 60))
                        drag = nil
                        guard minutes != 0 else { return }
                        let item = current(block.item)
                        let stretched = CalendarDrag.resized(item, edge: edge, blockStart: block.start,
                                                             blockEnd: block.end, minutes: minutes, day: day,
                                                             calendar: calendar)
                        save([stretched], restore: [item], added: [], message: "Changed \(item.title) ✨")
                    }
            )
            .accessibilityLabel(edge == .start ? "Change start" : "Change end")
    }

    private func moveGesture(_ block: CalendarLayout.Block, day: Date, width: CGFloat) -> HoldDrag {
        HoldDrag { value in
            holding = true
            if CalendarMirror.isEvent(block.item) {
                if undo == nil {
                    withAnimation { undo = UndoMove(message: "Calendar events move in your Calendar app",
                                                    restore: [], remove: []) }
                }
                return
            }
            if AnswerNeeded.isStandIn(block.item) {
                if undo == nil {
                    withAnimation { undo = UndoMove(message: "Answer it first: tap to say if you’re going",
                                                    restore: [], remove: []) }
                }
                return
            }
            if Repeats.isProjection(block.item) {
                if undo == nil {
                    withAnimation { undo = UndoMove(message: "Move the next one, or open it to change them all",
                                                    restore: [], remove: []) }
                }
                return
            }
            if drag == nil {
                Haptics.press()
                withAnimation(.snappy) { selectedId = block.id }
                drag = BlockDrag(block: block, day: day, kind: .move)
            }
            drag?.translation = value.globalTranslation
        } onEnd: { value in
            holding = false
            heldUntil = Date().addingTimeInterval(0.3)
            drag = nil
            guard let value, !Repeats.isProjection(block.item), !CalendarMirror.isEvent(block.item),
                  !AnswerNeeded.isStandIn(block.item) else { return }
            let translation = value.globalTranslation
            let minutes = CalendarDrag.snapped(Double(translation.height / hourHeight * 60))
            let days = CalendarDrag.days(Double(translation.width), columnWidth: Double(width))
            guard minutes != 0 || days != 0 else { return }  // held, not moved: it stays picked, with its dots
            let item = current(block.item)
            let move = PendingMove(item: item, block: block, day: day, days: days, minutes: minutes)
            if item.repeatRule != nil {
                pendingMove = move
            } else {
                let moved = CalendarDrag.moved(item, day: day, blockStart: block.start, blockEnd: block.end,
                                               days: days, minutes: minutes, calendar: calendar)
                save([moved], restore: [item], added: [], message: "Moved \(item.title) to \(whenText(moved)) ✨")
            }
        }
    }

    private func drawGesture(on day: Date) -> HoldDrag {
        HoldDrag { value in
            holding = true
            let from = Double(value.startLocal.y / hourHeight * 60)
            let to = Double(value.local.y / hourHeight * 60)
            if drawing == nil {
                Haptics.press()
                selectedId = nil
            }
            drawing = Drawing(day: day, from: from, to: to)
        } onEnd: { value in
            holding = false
            heldUntil = Date().addingTimeInterval(0.3)
            drawing = nil
            guard let value else { return }
            let span = CalendarDrag.drawn(from: Double(value.startLocal.y / hourHeight * 60),
                                          to: Double(value.local.y / hourHeight * 60))
            guard let start = calendar.date(byAdding: .minute, value: span.start, to: day) else { return }
            tapHintSeen = true
            new(start, span.end - span.start)
        }
    }

    private func drawnPreview(_ drawing: Drawing, width: CGFloat) -> some View {
        let span = CalendarDrag.drawn(from: drawing.from, to: drawing.to)
        let start = calendar.date(byAdding: .minute, value: span.start, to: drawing.day) ?? drawing.day
        let end = calendar.date(byAdding: .minute, value: span.end, to: drawing.day) ?? drawing.day
        return RoundedRectangle(cornerRadius: 6)
            .fill(Theme.primarySoft)
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Theme.primary, lineWidth: 1.5))
            .overlay(alignment: .topLeading) {
                Text("\(start.formatted(date: .omitted, time: .shortened)) – \(end.formatted(date: .omitted, time: .shortened))")
                    .font(.system(size: compact ? 9 : 11, weight: .semibold))
                    .foregroundStyle(Theme.primary)
                    .padding(4)
            }
            .frame(width: width - 2, height: max(CGFloat(span.end - span.start) / 60 * hourHeight - 1, 12))
            .offset(x: 1, y: CGFloat(span.start) / 60 * hourHeight)
            .allowsHitTesting(false)
    }

    /// "Wed 2:30 PM" while moving, "until 1:30 PM · 2 hrs 30 min" while stretching.
    private func dragLabel(_ block: CalendarLayout.Block, day: Date, start: Int, end: Int, width: CGFloat) -> some View {
        var text = ""
        if let drag {
            switch drag.kind {
            case .move:
                let days = CalendarDrag.days(Double(drag.translation.width), columnWidth: Double(width))
                let target = calendar.date(byAdding: .day, value: days, to: day) ?? day
                let moment = calendar.date(byAdding: .minute, value: start, to: target) ?? target
                text = moment.formatted(.dateTime.weekday(.abbreviated).hour().minute())
            case .stretch(let edge):
                let length = WhenSelection.lengthLabel(end - start)
                let minute = edge == .start ? start : end
                let moment = calendar.date(byAdding: .minute, value: minute, to: day) ?? day
                text = (edge == .start ? "from " : "until ") + moment.formatted(date: .omitted, time: .shortened)
                    + " · " + length
            }
        }
        return Text(text)
            .font(.caption.weight(.semibold))
            .foregroundStyle(Theme.background)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(Theme.text, in: RoundedRectangle(cornerRadius: 8))
            .fixedSize()
    }

    private func undoToast(_ undo: UndoMove) -> some View {
        HStack {
            Text(undo.message)
                .font(.subheadline)
            Spacer(minLength: 8)
            if !undo.restore.isEmpty {
                Button("Undo") { undoLast(undo) }
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(Theme.primarySoft)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(Theme.text, in: RoundedRectangle(cornerRadius: 14))
        .foregroundStyle(Theme.background)
    }

    /// The item as it is in the store now (the layout may be a moment behind).
    private func current(_ item: Item) -> Item {
        store.items.first { $0.id == item.id } ?? item
    }

    private func whenText(_ item: Item) -> String {
        (item.startAt ?? Date()).formatted(.dateTime.weekday(.abbreviated).hour().minute())
    }

    private func save(_ changed: [Item], restore: [Item], added: [Item], message: String) {
        for item in changed { store.update(item) }
        if !added.isEmpty { store.add(added) }
        Haptics.success()
        withAnimation(.snappy) { undo = UndoMove(message: message, restore: restore, remove: added) }
    }

    private func moveAll(_ move: PendingMove) {
        pendingMove = nil
        let moved = CalendarDrag.movedSeries(move.item, day: move.day, blockStart: move.block.start,
                                             blockEnd: move.block.end, days: move.days, minutes: move.minutes,
                                             calendar: calendar)
        save([moved], restore: [move.item], added: [], message: "Moved them all ✨")
    }

    private func moveJustThisOne(_ move: PendingMove) {
        pendingMove = nil
        let (single, series) = CalendarDrag.detached(move.item, day: move.day, blockStart: move.block.start,
                                                     blockEnd: move.block.end, days: move.days,
                                                     minutes: move.minutes, now: Date(), calendar: calendar)
        if let series {
            save([series], restore: [move.item], added: [single], message: "Moved this one to \(whenText(single)) ✨")
        } else {
            // That was the last one: just move it.
            let moved = CalendarDrag.moved(move.item, day: move.day, blockStart: move.block.start,
                                           blockEnd: move.block.end, days: move.days, minutes: move.minutes,
                                           calendar: calendar)
            save([moved], restore: [move.item], added: [], message: "Moved \(move.item.title) ✨")
        }
    }

    private func undoLast(_ undo: UndoMove) {
        for item in undo.restore { store.update(item) }
        if !undo.remove.isEmpty { store.delete(undo.remove) }
        Haptics.light()
        withAnimation { self.undo = nil }
    }

    /// Work and school hours behind the plans (38.7): work a solid block in the theme's
    /// boldest color, school softer with a stripe, each in the color picked for it (38.8).
    /// For every way of planning; plans still sit on top.
    @ViewBuilder
    private func workBands(_ day: Date, width: CGFloat) -> some View {
        let schedules = store.typedSchedules
        if shownArea != Item.Area.personal.rawValue, !schedules.isEmpty,
           let next = calendar.date(byAdding: .day, value: 1, to: day) {
            ForEach(Array(workBlocks(on: day, schedules).enumerated()), id: \.offset) { _, block in
                let start = max(block.start, day), end = min(block.end, next)
                let top = CGFloat(start.timeIntervalSince(day) / 3600) * hourHeight
                let height = CGFloat(end.timeIntervalSince(start) / 3600) * hourHeight
                let look = schedules.first { $0.id == block.scheduleId }
                    .map { ScheduleLook.of($0, among: schedules) } ?? .bold
                ScheduleBlockShape(
                    look: look,
                    title: "\(block.area == .school ? "🎓" : "💼") \(block.name)",
                    detail: compact ? "" : "\(block.start.formatted(date: .omitted, time: .shortened)) – \(block.end.formatted(date: .omitted, time: .shortened))",
                    showsWords: height > 24)
                    .frame(width: max(width - 2, 0), height: max(height - 1, 0))
                    .offset(x: 1, y: top)
                    .allowsHitTesting(false)
                    .accessibilityLabel("\(block.name) hours")
            }
        }
    }

    /// Work and school stretches on a day, for the area shown.
    private func workBlocks(on day: Date, _ schedules: [Schedule]) -> [Schedules.Block] {
        guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { return [] }
        let area = Item.Area(rawValue: shownArea)
        return Schedules.blocks(schedules, from: day, to: next, calendar: calendar)
            .filter { area == nil || $0.area == area }
    }

    /// A plan on top of work or school moves over a little, so the hours still show
    /// beside it (38.1). Not in Week: the columns are too narrow.
    private func workInset(_ block: CalendarLayout.Block, day: Date, width: CGFloat) -> CGFloat {
        guard !compact, block.columns == 1, shownArea != Item.Area.personal.rawValue else { return 0 }
        let overlaps = workBlocks(on: day, store.typedSchedules).contains { work in
            let start = Int(work.start.timeIntervalSince(day) / 60), end = Int(work.end.timeIntervalSince(day) / 60)
            return block.start < end && block.end > start
        }
        return overlaps ? width * 0.3 : 0
    }

    /// Usual habit times I asked to see ("Show on my calendar"): a soft labeled band,
    /// not a plan. Always shown when on, since I turned it on myself.
    @ViewBuilder
    private func habitBands(_ day: Date, width: CGFloat) -> some View {
        if let next = calendar.date(byAdding: .day, value: 1, to: day) {
            let challengeHabits = Challenges.shared.calendarHabitIds(on: Habits.dayKey(day, calendar: calendar))
            ForEach(Array(Habits.usualTimes(store.habits, from: day, to: next, calendar: calendar, always: challengeHabits).enumerated()),
                    id: \.offset) { _, usual in
                let start = max(usual.start, day), end = min(usual.end, next)
                let top = CGFloat(start.timeIntervalSince(day) / 3600) * hourHeight
                let height = CGFloat(end.timeIntervalSince(start) / 3600) * hourHeight
                Rectangle()
                    .fill(Theme.complementary.opacity(0.08))
                    .overlay(alignment: .topLeading) {
                        if !compact {
                            Text("\(challengeHabits.contains(usual.habitId) ? "🏆 " : "")\(usual.emoji) \(usual.name)")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(Theme.secondaryText)
                                .padding(.horizontal, 4)
                                .padding(.top, 2)
                        }
                    }
                    .overlay(alignment: .leading) {
                        Rectangle().fill(Theme.complementary.opacity(0.4)).frame(width: 2)
                    }
                    .frame(width: width, height: max(height, 0))
                    .offset(y: top)
                    .allowsHitTesting(false)
                    .accessibilityLabel(challengeHabits.contains(usual.habitId) ? "Usually \(usual.name), in a challenge" : "Usually \(usual.name)")
            }
        }
    }

    /// 📸 A diary's daily reminder (65.7): a small block at its time, not a plan. It's never
    /// busy for friends. Tap it: today's picture or page. Done for that day: ✓, faded.
    @ViewBuilder
    private func diaryBlocks(_ day: Date, width: CGFloat) -> some View {
        if let next = calendar.date(byAdding: .day, value: 1, to: day) {
            ForEach(Array(DiaryReminders.blocks(lists: store.lists, entries: store.entries, from: day, to: next,
                                                calendar: calendar, reminder: { DiaryReminder.get($0) }).enumerated()),
                    id: \.offset) { _, block in
                let top = CGFloat(block.start.timeIntervalSince(day) / 3600) * hourHeight
                Button {
                    Haptics.tap()
                    AppRouter.shared.diaryCapture = block.listId
                } label: {
                    Text(block.done ? "\(block.title) ✓" : block.title)
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(block.done ? Theme.secondaryText : Theme.onPrimary)
                        .lineLimit(1)
                        .padding(.horizontal, 5)
                        .frame(width: max(width * 0.62, 60), height: max(hourHeight / 2 - 2, 14), alignment: .leading)
                        .background(block.done ? Theme.surface : Theme.primary.opacity(0.85),
                                    in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                        .opacity(block.done ? 0.7 : 1)
                }
                .buttonStyle(.plain)
                .offset(x: width * 0.38 - 2, y: top + 1)
                .accessibilityLabel(block.done ? "\(block.title), done today" : "\(block.title). Tap to add today’s")
            }
        }
    }

    /// Tapping a day's date: a new plan at the next hour today, else 9 AM.
    private func defaultTime(on day: Date) -> Date {
        if calendar.isDate(day, inSameDayAs: now) {
            let next = calendar.component(.hour, from: now) + 1
            return calendar.date(bySettingHour: min(next, 23), minute: 0, second: 0, of: day) ?? day
        }
        return calendar.date(bySettingHour: 9, minute: 0, second: 0, of: day) ?? day
    }

}

/// One timed thing on the timeline. The shape says what kind it is: a plan is
/// solid, a to-do is soft with a stripe, one without a real time yet is dashed,
/// a done one is faded and crossed out. The color says the area (when School &
/// work is on): my color for personal, the theme's second color for work and
/// school, with its icon so color isn't the only clue.
private struct BlockView: View {
    let block: CalendarLayout.Block
    let compact: Bool
    /// School & work on (read once by the columns, not by every block).
    let areasOn: Bool
    var hourHeight: CGFloat = 52

    /// How tall it is on screen, in points.
    private var height: CGFloat { CGFloat(block.end - block.start) / 60 * hourHeight }

    private var item: Item { block.item }
    private var isPlan: Bool { item.kind == .plan }
    private var isDone: Bool { item.status == .done }
    private var isSoft: Bool { block.softLabel != nil }
    /// From an occasion: a sparkly block with faces and who's going (37.9).
    private var isOccasion: Bool { PlanCalendar.isOccasion(item) && !isCrossed }
    private var occasion: SharedPlan? { isOccasion ? SharedPlans.shared.plan(forItem: item.id) : nil }
    /// An invite I haven't answered: just an outline (36.1).
    private var isPending: Bool { AnswerNeeded.isStandIn(item) }
    /// Can't go or didn't go, kept crossed out (36.1, 36.5).
    private var isCrossed: Bool { item.crossedOut == true }
    /// A maybe: striped (36.1).
    private var isMaybe: Bool { item.firmness == .tentative && !isCrossed && !isPending }
    /// The little word on top: ⏳ ANSWER, 🤔 MAYBE, CAN'T GO or DIDN'T GO.
    private var rsvpTag: String? {
        if isPending { return "⏳ ANSWER" }
        if isMaybe { return "🤔 MAYBE" }
        if isCrossed {
            let theirs = PlanCalendar.isOccasion(item) || ItemStore.shared.share(for: item.id) != nil
            return theirs ? "CAN’T GO" : "DIDN’T GO"
        }
        return nil
    }
    /// Work or school, when areas are on.
    private var area: Item.Area? {
        guard areasOn, let area = item.area, area != .personal else { return nil }
        return area
    }

    /// From the phone's calendar: its own color as a stripe, on a plain block.
    private var phoneColor: Color? {
        CalendarService.shared.color(of: item).map { Color(hex: $0) }
    }

    private var fill: Color {
        if isPending { return Theme.background }
        if isCrossed { return Theme.surfaceSecondary }
        if isSoft || phoneColor != nil { return Theme.surface }
        if area != nil { return isPlan ? Theme.complementary : Theme.complementarySoft }
        return isPlan ? Theme.primary : Theme.primarySoft
    }

    private var ink: Color {
        if isOccasion { return .white }
        if isPending || isCrossed { return Theme.text }
        if isSoft || phoneColor != nil { return Theme.text }
        if area != nil { return Theme.onComplementary }
        return isPlan ? Theme.onPrimary : Theme.text
    }

    private var accent: Color { area != nil ? Theme.onComplementary : Theme.primary }

    /// Lines the title gets: as many as fit (narrow Week columns need them).
    private var titleLines: Int { max(1, min(Int((height - 4) / (compact ? 12 : 15)), compact ? 4 : 3)) }

    private var content: some View {
        VStack(alignment: .leading, spacing: 1) {
            if let rsvpTag, height >= 30 {
                Text(rsvpTag)
                    .font(.system(size: compact ? 7 : 8, weight: .heavy))
                    .tracking(0.3)
                    .foregroundStyle(isPending ? Theme.primary : Theme.text)
                    .lineLimit(1)
            }
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                if let area {
                    Image(systemName: area.symbol)
                        .font(.system(size: compact ? 7 : 9, weight: .semibold))
                        .accessibilityHidden(true)
                }
                Text(isOccasion ? "🎊 " + item.title : item.title)
                    .font(.system(size: compact ? 10 : 12, weight: isOccasion ? .bold : .semibold))
                    .strikethrough(isDone || isCrossed)
                    .lineLimit(titleLines)
                    .minimumScaleFactor(compact ? 0.85 : 1)
            }
            if height >= 40, !compact {
                Text(block.softLabel ?? ItemFormat.scheduleLabel(for: item))
                    .font(.system(size: 10))
                    .opacity(0.85)
                    .lineLimit(1)
            }
            if height >= 64, !compact, let place = item.location {
                Text("📍 " + place)
                    .font(.system(size: 10))
                    .opacity(0.85)
                    .lineLimit(1)
            }
            // From the phone's calendar: where it's from, so it's clear why it can't be changed here.
            if height >= 52, !compact, let info = CalendarService.shared.info(of: item) {
                Text("📅 " + CalendarMirror.tag(info))
                    .font(.system(size: 9, weight: .medium))
                    .opacity(0.7)
                    .lineLimit(1)
            }
            if height >= 76, !compact, let plan = occasion, !plan.going.isEmpty {
                Text("✨ \(plan.going.count) going")
                    .font(.system(size: 10, weight: .semibold))
                    .opacity(0.9)
                    .lineLimit(1)
            }
            if height >= 84, !compact, let people = item.people, !people.isEmpty {
                Text("With " + people.joined(separator: ", "))
                    .font(.system(size: 10))
                    .opacity(0.85)
                    .lineLimit(1)
            }
        }
    }

    private var label: String {
        var text = item.title
        if let info = CalendarService.shared.info(of: item) { text += ", from " + CalendarMirror.tag(info) }
        if let area { text += ", " + area.title }
        if isDone { text += ", done" }
        if isPending { text += ", needs your answer" }
        if isMaybe { text += ", maybe" }
        if isCrossed { text += PlanCalendar.isOccasion(item) || ItemStore.shared.share(for: item.id) != nil ? ", can’t go" : ", didn’t go" }
        return text
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: 6, style: .continuous) }

    @ViewBuilder
    private var background: some View {
        if isOccasion {
            ZStack {
                PlanLook.gradient
                RadialGradient(colors: [.white.opacity(0.35), .clear], center: UnitPoint(x: 0.85, y: 0.15),
                               startRadius: 0, endRadius: 80)
            }
            .clipShape(shape)
        } else {
            shape.fill(fill)
        }
    }

    @ViewBuilder
    private var dashes: some View {
        if isPending {
            shape.strokeBorder(Theme.primary, lineWidth: 2)
        } else if isSoft {
            // No real time yet: dashed, so it doesn't look like a fixed slot.
            shape.strokeBorder(accent, style: StrokeStyle(lineWidth: 1, dash: [3, 2]))
        }
    }

    @ViewBuilder
    private var stripe: some View {
        if let phoneColor {
            RoundedRectangle(cornerRadius: 2).fill(phoneColor).frame(width: 4)
        } else if !isPlan && !isSoft {
            RoundedRectangle(cornerRadius: 2).fill(accent).frame(width: 3)
        }
    }

    var body: some View {
        content
            .padding(.horizontal, compact ? 3 : 5)
            .padding(.vertical, height < 20 ? 0 : 2)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .clipped()
            .background { background }
            .overlay(alignment: .topTrailing) {
                if let plan = occasion, height >= 40, !compact {
                    FaceStack(people: plan.going.map { (id: $0.accountId ?? $0.id, name: $0.name) }, size: 18, limit: 3)
                        .padding(4)
                }
            }
            .overlay { if isMaybe { MaybeStripes().clipShape(shape).allowsHitTesting(false) } }
            .overlay { dashes }
            .overlay(alignment: .leading) { stripe }
            .foregroundStyle(ink)
            .opacity(isDone ? 0.5 : isCrossed ? 0.55 : 1)
            .contentShape(Rectangle())
            .accessibilityElement(children: .combine)
            .accessibilityLabel(label)
    }
}

/// Thin diagonal stripes on a maybe (36.1).
struct MaybeStripes: View {
    var color: Color = Theme.text

    var body: some View {
        Canvas { context, size in
            var path = Path()
            let gap: CGFloat = 7
            var x = -size.height
            while x < size.width {
                path.move(to: CGPoint(x: x, y: size.height))
                path.addLine(to: CGPoint(x: x + size.height, y: 0))
                x += gap
            }
            context.stroke(path, with: .color(color.opacity(0.12)), lineWidth: 2)
        }
        .accessibilityHidden(true)
    }
}

/// Pick the hours that fill the screen in "My hours".
private struct MyHoursSheet: View {
    let hours: MyHours
    let save: (MyHours) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var start = 9
    @State private var end = 17

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("From", selection: $start) {
                        ForEach(0..<24, id: \.self) { Text(Rhythm.clock($0 * 60)).tag($0) }
                    }
                    Picker("To", selection: $end) {
                        ForEach(1...24, id: \.self) { Text(Rhythm.clock(($0 % 24) * 60)).tag($0) }
                    }
                } footer: {
                    Text("These hours fill the screen. Scroll to see the rest of the day.")
                }
            }
            .navigationTitle("My hours")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        save(MyHours.clamped(start: start, end: end))
                        dismiss()
                    }
                }
            }
            .onAppear { start = hours.start; end = hours.end }
        }
    }
}
