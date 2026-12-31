import SwiftUI

/// My schedule (38.6): every work and school schedule, adding from a photo, and its
/// reminders. From my profile, and Settings → Work & school.
struct SchedulesView: View {
    @Environment(ItemStore.self) private var store
    @State private var editing: Schedule?
    @State private var photoFor: PhotoTarget?
    @State private var pickingPhoto = false
    @AppStorage(WorkDay.nightBeforeKey) private var nightBefore = true
    @AppStorage(WorkDay.earlyWakeKey) private var earlyWake = true
    @AppStorage(WorkDay.askNextKey) private var askNext = true

    private var mine: [Schedule] { store.schedules.filter { $0.isCurrent } }

    var body: some View {
        Form {
            Section {
                ForEach(mine) { schedule in
                    Button {
                        editing = schedule
                    } label: {
                        HStack(spacing: 12) {
                            Text(schedule.area == .school ? "🎓" : "💼").font(.title3)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(schedule.name)
                                    .font(.body.weight(.semibold))
                                    .foregroundStyle(Theme.text)
                                Text(line(schedule))
                                    .font(.footnote)
                                    .foregroundStyle(Theme.secondaryText)
                            }
                            Spacer(minLength: 0)
                            Circle()
                                .fill(ScheduleLook.of(schedule, among: mine).fill)
                                .frame(width: 14, height: 14)
                                .accessibilityHidden(true)
                            Image(systemName: "chevron.right")
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(Theme.secondaryText)
                        }
                    }
                }
                .onDelete { offsets in
                    for index in offsets { store.deleteSchedule(mine[index]) }
                }
            } footer: {
                if mine.isEmpty {
                    Text(brand: "Optional. wait. plans around these, understands \"after work\" or \"after school\", and gives you a heads-up the night before.")
                }
            }

            Section {
                HStack(spacing: 10) {
                    Button {
                        if mine.count == 1, let only = mine.first { photoFor = PhotoTarget(id: only.id) }
                        else if mine.isEmpty { editing = Schedule(name: "Work") }
                        else { pickingPhoto = true }
                    } label: {
                        Label("Add from a photo", systemImage: "camera")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .background(Theme.primary, in: Capsule())
                            .foregroundStyle(Theme.onPrimary)
                    }
                    .confirmationDialog("Which schedule?", isPresented: $pickingPhoto, titleVisibility: .visible) {
                        ForEach(mine) { schedule in
                            Button(schedule.name) { photoFor = PhotoTarget(id: schedule.id) }
                        }
                    }
                    Button {
                        editing = Schedule(name: "Work")
                    } label: {
                        Label("Add hours", systemImage: "pencil")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .background(Theme.primarySoft, in: Capsule())
                            .foregroundStyle(Theme.onPrimarySoft)
                    }
                }
                .buttonStyle(.plain)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
            }

            Section {
                Toggle(isOn: $nightBefore) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("The night before I work")
                        Text("“Work tomorrow · 9 – 5”").font(.footnote).foregroundStyle(Theme.secondaryText)
                    }
                }
                Toggle(isOn: $earlyWake) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Wake-up offer for early ones")
                        Text("Before 7 AM").font(.footnote).foregroundStyle(Theme.secondaryText)
                    }
                }
                Toggle(isOn: $askNext) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Ask for my next schedule")
                        Text("When your shifts run out").font(.footnote).foregroundStyle(Theme.secondaryText)
                    }
                }
            } header: {
                Text("Reminders")
            } footer: {
                Text("Also in Settings → Work & school. Friends never see your schedule unless you share free time (busy or free only).")
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .navigationTitle("My schedule")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    editing = Schedule(name: "Work")
                } label: {
                    Image(systemName: "plus")
                }
                .accessibilityLabel("Add a schedule")
            }
        }
        .onChange(of: nightBefore) { NotificationScheduler.shared.reschedule(items: store.items) }
        .onChange(of: earlyWake) { NotificationScheduler.shared.reschedule(items: store.items) }
        .onChange(of: askNext) { NotificationScheduler.shared.reschedule(items: store.items) }
        .sheet(item: $editing) { schedule in
            ScheduleEditorView(schedule: schedule)
        }
        .sheet(item: $photoFor) { target in
            SchedulePhotoSheet(scheduleId: target.id)
                .environment(store)
        }
    }

    /// "Shifts · next week not added yet", "Shifts until Sat, Dec 26", "Mon–Fri 9 AM – 5 PM".
    private func line(_ schedule: Schedule) -> String {
        guard schedule.kind == .changing else { return Schedules.summary(schedule) }
        let today = Calendar.current.startOfDay(for: Date())
        guard let lastKey = WorkDay.lastShiftDay(schedule),
              let last = Habits.date(fromKey: lastKey, calendar: .current), last >= today else {
            return "Shifts · none coming up"
        }
        let days = Calendar.current.dateComponents([.day], from: today, to: last).day ?? 0
        if days < 7 { return "Shifts · next week not added yet" }
        return "Shifts until \(last.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()))"
    }
}

/// Make or change one schedule. Everything has a quick default; nothing is required.
struct ScheduleEditorView: View {
    @Environment(ItemStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var schedule: Schedule
    @State private var sameHours: Bool
    @State private var newShiftDay = Date()
    @State private var newShiftStart = 9 * 60
    @State private var newShiftEnd = 17 * 60
    /// "Complicated? Just tell wait.": the chat, right over this editor.
    @State private var showsChat = false
    @State private var showsChanges = false
    @State private var schedulesBefore = 0
    private let isNew: Bool

    init(schedule: Schedule) {
        var schedule = schedule
        isNew = schedule.week.isEmpty && schedule.shifts.isEmpty && schedule.rotation == nil
        if schedule.week.isEmpty && schedule.kind == .weekly && schedule.rotation == nil {
            schedule.week = Preset.weekdays.week
        }
        _schedule = State(initialValue: schedule)
        _sameHours = State(initialValue: Set(schedule.week.map { "\($0.start)-\($0.end)" }).count <= 1)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Button { showsChat = true } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "bubble.left.and.text.bubble.right.fill")
                                .font(.title3)
                                .foregroundStyle(Theme.onPrimary)
                                .frame(width: 40, height: 40)
                                .background(Theme.primary, in: RoundedRectangle(cornerRadius: 10))
                            VStack(alignment: .leading, spacing: 2) {
                                Text(brand: "Complicated? Just tell wait.")
                                    .font(.body.weight(.semibold))
                                    .foregroundStyle(Theme.text)
                                Text("Say \"I work Mon–Fri 9 to 5\" or send a screenshot of your schedule.")
                                    .font(.footnote)
                                    .foregroundStyle(Theme.secondaryText)
                            }
                            Spacer(minLength: 0)
                            Image(systemName: "chevron.right")
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(Theme.secondaryText)
                        }
                    }
                    .buttonStyle(.plain)
                }

                Section {
                    Picker("It's for", selection: $schedule.area) {
                        Text("Work").tag(Item.Area.work)
                        Text("School").tag(Item.Area.school)
                    }
                    .pickerStyle(.segmented)
                    .onChange(of: schedule.area) { old, new in
                        // The name follows Work / School until I've typed my own.
                        let name = schedule.name.trimmingCharacters(in: .whitespaces)
                        if name.isEmpty || name == old.title { schedule.name = new.title }
                    }
                    TextField("Name (Work, Hospital, Classes…)", text: $schedule.name)
                    Picker("Your hours are", selection: $schedule.kind) {
                        ForEach(Schedule.Kind.allCases) { Text($0.label).tag($0) }
                    }
                    .onChange(of: schedule.kind) { _, kind in
                        if kind == .rotation && schedule.rotation == nil {
                            schedule.rotation = Schedule.Rotation(startDay: Habits.dayKey(Date(), calendar: .current))
                        }
                    }
                } footer: {
                    Text(Schedules.summary(schedule))
                }

                if let linked = linkedCalendar {
                    Section {
                        Button("Use only what I typed") {
                            CalendarService.shared.prefs.usedAs[linked.id] = nil
                        }
                    } footer: {
                        Text("Days your “\(linked.title)” calendar has events use those times. Every other day uses the hours here.")
                    }
                }

                colorSection

                switch schedule.kind {
                case .weekly: weekly
                case .rotation: rotation
                case .changing: shifts
                }

                // One-off changes stay out of the way until wanted.
                if schedule.kind != .changing {
                    if showsChanges || !schedule.shifts.isEmpty || !schedule.offDays.isEmpty {
                        shifts
                    } else {
                        Section {
                            Button {
                                withAnimation { showsChanges = true }
                            } label: {
                                Label("A different shift or a day off", systemImage: "calendar.badge.plus")
                            }
                        }
                    }
                }

                if !isNew {
                    Section {
                        Button("Delete schedule", role: .destructive) {
                            store.deleteSchedule(schedule)
                            dismiss()
                        }
                    } footer: {
                        Text("Shifts that already happened stay on your calendar, so you can look back. Everything from today on goes.")
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle(isNew ? "New \(schedule.area == .school ? "school" : "work") schedule" : schedule.name)
            .navigationBarTitleDisplayMode(.inline)
            .sheet(isPresented: $showsChat, onDismiss: {
                // Told wait. instead: it saved the schedule, so this editor is done.
                if store.schedules.count > schedulesBefore { dismiss() }
            }) {
                CaptureView(start: .typing)
            }
            .onChange(of: showsChat) { _, shows in
                if shows { schedulesBefore = store.schedules.count }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        store.save(schedule)
                        Haptics.success()
                        dismiss()
                    }
                }
            }
        }
    }

    // MARK: Color (38.8)

    /// The look it has now: picked, or the default for its kind.
    private var look: ScheduleLook {
        let others = store.schedules.filter { $0.id != schedule.id } + [schedule]
        return ScheduleLook.of(schedule, among: others)
    }

    /// The phone calendar whose events are this schedule's hours, if any.
    private var linkedCalendar: CalendarMirror.Info? {
        let phone = CalendarService.shared
        guard phone.hasAccess else { return nil }
        return CalendarMirror.linkedCalendar(of: schedule.id, calendars: phone.calendars, prefs: phone.prefs)
    }

    private var colorSection: some View {
        Section {
            HStack(spacing: 0) {
                ForEach(ScheduleLook.allCases) { option in
                    let isOn = option == look
                    Button {
                        schedule.color = option.rawValue
                        Haptics.tap()
                    } label: {
                        VStack(spacing: 4) {
                            Circle()
                                .fill(option.fill)
                                .overlay { if !option.isSolid { Circle().strokeBorder(option.stripe, lineWidth: 3) } }
                                .frame(width: 40, height: 40)
                                .padding(3)
                                .overlay { if isOn { Circle().strokeBorder(Theme.text, lineWidth: 2) } }
                            Text(option.label)
                                .font(.caption2)
                                .foregroundStyle(Theme.secondaryText)
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(option.label)
                    .accessibilityAddTraits(isOn ? .isSelected : [])
                }
            }
            ScheduleBlockShape(
                look: look,
                title: "\(schedule.area == .school ? "🎓" : "💼") \(schedule.name.isEmpty ? schedule.area.title : schedule.name)",
                detail: previewHours)
                .frame(height: 56)
                .accessibilityHidden(true)
        } header: {
            Text("Color on your calendar")
        } footer: {
            Text("All from your theme, so they always match. Switch themes and it follows along. Work starts Bold, school Soft, and a second job Strong, so two jobs look different.")
        }
    }

    private var previewHours: String {
        switch schedule.kind {
        case .weekly: sortedWeek.first.map { Schedules.clock($0.start, $0.end) } ?? ""
        case .rotation: schedule.rotation.map { Schedules.clock($0.start, $0.end) } ?? ""
        case .changing: schedule.shifts.first.map { Schedules.clock($0.start, $0.end) } ?? ""
        }
    }

    // MARK: Same every week

    private enum Preset: String, CaseIterable, Identifiable {
        case weekdays, weekend, everyDay
        var id: String { rawValue }
        var label: String {
            switch self {
            case .weekdays: "Mon–Fri"
            case .weekend: "Weekends"
            case .everyDay: "Every day"
            }
        }
        var days: [Int] {
            switch self {
            case .weekdays: [2, 3, 4, 5, 6]
            case .weekend: [1, 7]
            case .everyDay: Array(1...7)
            }
        }
        var week: [Schedule.DayHours] { days.map { .init(weekday: $0, start: 9 * 60, end: 17 * 60) } }
    }

    /// Mon … Sun.
    private let weekdays = [2, 3, 4, 5, 6, 7, 1]

    @ViewBuilder
    private var weekly: some View {
        Section("Days") {
            HStack(spacing: 8) {
                ForEach(Preset.allCases) { preset in
                    Button(preset.label) { apply(preset) }
                        .buttonStyle(.bordered)
                        .font(.footnote)
                }
            }
            HStack(spacing: 6) {
                ForEach(weekdays, id: \.self) { weekday in
                    let isOn = schedule.week.contains { $0.weekday == weekday }
                    Button {
                        toggle(weekday)
                    } label: {
                        Text(Calendar.current.veryShortWeekdaySymbols[weekday - 1])
                            .font(.footnote.weight(.semibold))
                            .frame(maxWidth: .infinity, minHeight: 34)
                            .background(isOn ? Theme.primary : Theme.surfaceSecondary, in: Circle())
                            .foregroundStyle(isOn ? Theme.onPrimary : Theme.text)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Calendar.current.weekdaySymbols[weekday - 1])
                    .accessibilityAddTraits(isOn ? .isSelected : [])
                }
            }
        }

        if !schedule.week.isEmpty {
            Section("Hours") {
                Toggle("Same hours every day", isOn: $sameHours)
                    .onChange(of: sameHours) { _, same in
                        guard same, let first = sortedWeek.first else { return }
                        schedule.week = schedule.week.map { .init(weekday: $0.weekday, start: first.start, end: first.end) }
                    }
                if sameHours, let first = sortedWeek.first {
                    HoursRow(label: "From", start: first.start, end: first.end) { start, end in
                        schedule.week = schedule.week.map { .init(weekday: $0.weekday, start: start, end: end) }
                    }
                } else {
                    ForEach(sortedWeek, id: \.weekday) { day in
                        HoursRow(label: Calendar.current.shortWeekdaySymbols[day.weekday - 1], start: day.start, end: day.end) { start, end in
                            if let index = schedule.week.firstIndex(where: { $0.weekday == day.weekday }) {
                                schedule.week[index] = .init(weekday: day.weekday, start: start, end: end)
                            }
                        }
                    }
                }
            }
        }
    }

    private var sortedWeek: [Schedule.DayHours] {
        schedule.week.sorted { Schedules.order($0.weekday) < Schedules.order($1.weekday) }
    }

    private func apply(_ preset: Preset) {
        let hours = sortedWeek.first.map { ($0.start, $0.end) } ?? (9 * 60, 17 * 60)
        schedule.week = preset.days.map { .init(weekday: $0, start: hours.0, end: hours.1) }
        sameHours = true
    }

    private func toggle(_ weekday: Int) {
        if schedule.week.contains(where: { $0.weekday == weekday }) {
            schedule.week.removeAll { $0.weekday == weekday }
        } else {
            let hours = sortedWeek.first.map { ($0.start, $0.end) } ?? (9 * 60, 17 * 60)
            schedule.week.append(.init(weekday: weekday, start: hours.0, end: hours.1))
        }
    }

    // MARK: Rotation

    @ViewBuilder
    private var rotation: some View {
        if let current = schedule.rotation {
            Section {
                Picker("Counted in", selection: rotationBinding(\.unit, current)) {
                    ForEach(Schedule.Rotation.Unit.allCases) { Text($0.rawValue.capitalized).tag($0) }
                }
                .pickerStyle(.segmented)
                Stepper("\(current.on) \(current.unit.rawValue) on", value: rotationBinding(\.on, current), in: 1...60)
                Stepper("\(current.off) \(current.unit.rawValue) off", value: rotationBinding(\.off, current), in: 0...60)
                DatePicker("First day on", selection: Binding(
                    get: { Habits.date(fromKey: current.startDay, calendar: .current) ?? Date() },
                    set: { schedule.rotation?.startDay = Habits.dayKey($0, calendar: .current) }
                ), displayedComponents: .date)
                HoursRow(label: "Hours", start: current.start, end: current.end) { start, end in
                    schedule.rotation?.start = start
                    schedule.rotation?.end = end
                }
            } header: {
                Text("Rotation")
            } footer: {
                Text("Like 4 days on, 3 off, or 3 months on, 3 off. Pick a day your stretch on started.")
            }
        }
    }

    private func rotationBinding<T>(_ path: WritableKeyPath<Schedule.Rotation, T>, _ current: Schedule.Rotation) -> Binding<T> {
        Binding(
            get: { schedule.rotation?[keyPath: path] ?? current[keyPath: path] },
            set: { schedule.rotation?[keyPath: path] = $0 }
        )
    }

    // MARK: Dated shifts

    @ViewBuilder
    private var shifts: some View {
        let today = Habits.dayKey(Date(), calendar: .current)
        let upcoming = schedule.shifts.filter { $0.day >= today }.sorted { ($0.day, $0.start) < ($1.day, $1.start) }
        Section {
            ForEach(upcoming) { shift in
                LabeledContent(dayLabel(shift.day), value: Schedules.clock(shift.start, shift.end))
            }
            .onDelete { offsets in
                let gone = offsets.map { upcoming[$0] }
                schedule.shifts.removeAll { gone.contains($0) }
            }
            DatePicker("Day", selection: $newShiftDay, displayedComponents: .date)
            HoursRow(label: "Hours", start: newShiftStart, end: newShiftEnd) { start, end in
                newShiftStart = start
                newShiftEnd = end
            }
            Button {
                let day = Habits.dayKey(newShiftDay, calendar: .current)
                schedule.shifts.removeAll { $0.day == day }
                schedule.offDays.removeAll { $0 == day }
                schedule.shifts.append(.init(day: day, start: newShiftStart, end: newShiftEnd))
                newShiftDay = Calendar.current.date(byAdding: .day, value: 1, to: newShiftDay) ?? newShiftDay
            } label: {
                Label("Add shift", systemImage: "plus")
            }
            if schedule.kind != .changing {
                Button {
                    let day = Habits.dayKey(newShiftDay, calendar: .current)
                    schedule.shifts.removeAll { $0.day == day }
                    if !schedule.offDays.contains(day) { schedule.offDays.append(day) }
                } label: {
                    Label("Day off that day", systemImage: "sun.max")
                }
            }
        } header: {
            Text(schedule.kind == .changing ? "Shifts" : "Changes")
        } footer: {
            Text(schedule.kind == .changing
                 ? "Add your shifts as you get them, or send wait. a screenshot of your schedule. On a work day you'll get a heads-up with your hours."
                 : "A different shift or a day off just for one date.")
        }
    }

    private func dayLabel(_ key: String) -> String {
        guard let date = Habits.date(fromKey: key, calendar: .current) else { return key }
        return date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
    }
}

/// Start and end times as minutes after midnight. An end before the start runs overnight.
private struct HoursRow: View {
    let label: String
    let start: Int
    let end: Int
    let changed: (Int, Int) -> Void

    var body: some View {
        VStack(spacing: 2) {
            HStack {
                Text(label)
                Spacer()
                DatePicker("Start", selection: time(start) { changed($0, end) }, displayedComponents: .hourAndMinute)
                    .labelsHidden()
                Text("–").foregroundStyle(Theme.secondaryText)
                DatePicker("End", selection: time(end) { changed(start, $0) }, displayedComponents: .hourAndMinute)
                    .labelsHidden()
            }
            // A night shift: it shows on the calendar when it really happens, into the next morning (W3).
            if end <= start {
                Text("Ends the next morning")
                    .font(.caption)
                    .foregroundStyle(Theme.secondaryText)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
    }

    private func time(_ minutes: Int, set: @escaping (Int) -> Void) -> Binding<Date> {
        let midnight = Calendar.current.startOfDay(for: Date())
        return Binding(
            get: { midnight.addingTimeInterval(TimeInterval(minutes * 60)) },
            set: { date in
                let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
                set((parts.hour ?? 0) * 60 + (parts.minute ?? 0))
            }
        )
    }
}
