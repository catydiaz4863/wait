import SwiftUI

/// Setting up (or changing) the wake-up for one plan: when the alarm goes off, and
/// how long the check-in chat keeps me company.
struct WakeUpSheet: View {
    let itemId: String

    @Environment(ItemStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var center = WakeUpCenter.shared
    @State private var wakeAt = Date()
    @State private var minutes = WakeUp.defaultMinutes
    @State private var strictness = WakeStrictness.regular
    @State private var answers = WakeAnswerStyle.buttonsFirst
    @State private var denied = false
    @State private var loaded = false

    /// A plan, or a work or school shift (38.4: early ones offer a wake-up too).
    private var item: Item? {
        store.items.first { $0.id == itemId }
            ?? WorkDay.standIn(id: itemId, schedules: store.typedSchedules, now: Date(), calendar: .current)
    }
    private var wake: WakeUp? { center.wake(for: itemId) }

    var body: some View {
        NavigationStack {
            Form {
                if let item, let start = item.startAt {
                    Section {
                        DatePicker("Wake me at", selection: $wakeAt,
                                   in: ...start, displayedComponents: [.hourAndMinute])
                    } header: {
                        Text("\(item.title) · \(start.formatted(.dateTime.weekday(.wide).hour().minute()))")
                    } footer: {
                        Text("A real alarm with its own sound, even on silent. Stopping it doesn't count, only answering does.")
                    }

                    WakeUpStyleSections(minutes: $minutes, strictness: $strictness, answers: $answers)

                    if denied {
                        Section {
                            Label("wait. isn't allowed to set alarms. Turn it on in Settings → wait. → Alarms.",
                                  systemImage: "alarm.waves.left.and.right")
                                .foregroundStyle(Theme.warning)
                            if let url = URL(string: UIApplication.openSettingsURLString) {
                                Link("Open Settings", destination: url)
                            }
                        }
                    } else if !WakeAlarms.isSupported {
                        Section {
                            Label("Wake-ups need iOS 26 or later.", systemImage: "iphone")
                                .foregroundStyle(Theme.secondaryText)
                        }
                    }

                    if wake != nil {
                        Section {
                            Button("Turn off wake-up", role: .destructive) {
                                Task {
                                    await center.turnOff(itemId)
                                    NotificationScheduler.shared.reschedule(items: store.items)
                                    dismiss()
                                }
                            }
                        }
                    }
                } else {
                    Text("This plan needs a time for a wake-up.")
                        .foregroundStyle(Theme.secondaryText)
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle(wake == nil ? "Wake me up" : "Wake-up ✓")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(wake == nil ? "Set" : "Save") { save() }
                        .fontWeight(.semibold)
                        .disabled(item?.startAt == nil || !WakeAlarms.isSupported)
                }
            }
            .onAppear(perform: load)
        }
        .tint(Theme.primary)
    }

    private func load() {
        guard !loaded, let item, let start = item.startAt else { return }
        loaded = true
        wakeAt = wake?.wakeAt ?? WakeUps.defaultWakeAt(for: start, calendar: .current)
        minutes = wake?.minutes ?? center.lastMinutes
        if !WakeUp.minuteChoices.contains(minutes) { minutes = WakeUp.defaultMinutes }
        strictness = wake?.pushiness ?? center.lastStrictness
        answers = wake?.answerStyle ?? center.lastAnswers
        denied = WakeAlarms.permission() == .denied
    }

    private func save() {
        guard let item, let start = item.startAt else { return }
        // The picker shows only the time: put it on the plan's day (or the day before, for a past-midnight plan).
        let calendar = Calendar.current
        let time = calendar.dateComponents([.hour, .minute], from: wakeAt)
        var at = calendar.date(bySettingHour: time.hour ?? 7, minute: time.minute ?? 0, second: 0, of: start) ?? wakeAt
        if at > start { at = calendar.date(byAdding: .day, value: -1, to: at) ?? at }
        Task {
            if await center.set(for: item, wakeAt: at, minutes: minutes, strictness: strictness, answers: answers) {
                NotificationScheduler.shared.reschedule(items: store.items)
                Haptics.success()
                dismiss()
            } else {
                denied = true
                Haptics.light()
            }
        }
    }
}

/// On a morning plan's details: "⏰ Wake me up" or "⏰ Wake-up at 7:30 · 20 min".
struct WakeUpRow: View {
    let item: Item

    @State private var center = WakeUpCenter.shared
    @State private var showsSheet = false

    var body: some View {
        if item.kind == .plan, item.timePrecision == .exact, let start = item.startAt, start > Date(),
           item.status == .open {
            let wake = center.wake(for: item.id)
            Button {
                showsSheet = true
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: wake == nil ? "alarm" : "alarm.fill")
                        .foregroundStyle(Theme.primary)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(wake == nil ? "Wake me up for this" : "Wake-up at \(wake!.wakeAt.formatted(date: .omitted, time: .shortened))")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(Theme.text)
                        Text(wake == nil
                             ? "An alarm that checks you're really up"
                             : wake!.minutes == 0 ? "Then one answer and done" : "Then a \(wake!.minutes)-minute check-in chat")
                            .font(.caption)
                            .foregroundStyle(Theme.secondaryText)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Theme.secondaryText)
                }
                .padding(14)
                .background(Theme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
            .buttonStyle(.plain)
            .sheet(isPresented: $showsSheet) {
                WakeUpSheet(itemId: item.id)
                    .presentationDetents([.medium, .large])
            }
        }
    }
}

/// How long, how pushy and how I answer: on one wake-up, and as my defaults in Profile.
struct WakeUpStyleSections: View {
    @Binding var minutes: Int
    @Binding var strictness: WakeStrictness
    @Binding var answers: WakeAnswerStyle

    var body: some View {
        Section {
            Picker("Stay with me", selection: $minutes) {
                ForEach(WakeUp.minuteChoices, id: \.self) { choice in
                    Text(choice == 0 ? "Just wake me" : "\(choice) min").tag(choice)
                }
            }
            Picker("Answers", selection: $answers) {
                ForEach(WakeAnswerStyle.allCases) { Text($0.title).tag($0) }
            }
        } footer: {
            Text(minutes == 0
                 ? "One real answer and it's done."
                 : "Check-ins until you've been up this long and answered for real. Tell it what you're doing (\"doing my makeup\", \"in the shower\", \"at my desk\") and it goes with it.")
        }
        if minutes > 0 {
            Section("How pushy") {
                ForEach(WakeStrictness.allCases) { level in
                    Button {
                        strictness = level
                        Haptics.tap()
                    } label: {
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(level.title)
                                    .foregroundStyle(Theme.text)
                                Text(level.detail)
                                    .font(.caption)
                                    .foregroundStyle(Theme.secondaryText)
                            }
                            Spacer(minLength: 0)
                            if strictness == level {
                                Image(systemName: "checkmark")
                                    .foregroundStyle(Theme.primary)
                                    .fontWeight(.semibold)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}

/// Profile → Wake-ups: my usual choices, and a practice run.
struct WakeUpDefaultsView: View {
    @State private var center = WakeUpCenter.shared
    @State private var minutes = WakeUp.defaultMinutes
    @State private var strictness = WakeStrictness.regular
    @State private var answers = WakeAnswerStyle.buttonsFirst
    @State private var loaded = false
    @State private var practiceSet: Bool?

    var body: some View {
        Form {
            Section {
                Text("For important morning plans, wait. asks the night before if you want a wake-up. These are your usual choices; you can change them for any one wake-up.")
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondaryText)
            }
            WakeUpStyleSections(minutes: $minutes, strictness: $strictness, answers: $answers)
            Section {
                Button {
                    Task {
                        center.saveDefaults(minutes: minutes, strictness: strictness, answers: answers)
                        practiceSet = await center.practice()
                        if practiceSet == true { Haptics.success() } else { Haptics.light() }
                    }
                } label: {
                    Label(practiceSet == true ? "Set for 1 minute from now" : "Practice a wake-up", systemImage: "alarm")
                }
            } footer: {
                Text(practiceSet == false
                     ? "wait. isn't allowed to set alarms (needs iOS 26). Check Settings → wait. → Alarms."
                     : "A real alarm in a minute with these choices (a short 5-minute chat). Lock your phone to see it like in the morning.")
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .navigationTitle("Wake-ups")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            guard !loaded else { return }
            loaded = true
            minutes = center.lastMinutes
            strictness = center.lastStrictness
            answers = center.lastAnswers
        }
        .onChange(of: minutes) { center.saveDefaults(minutes: minutes, strictness: strictness, answers: answers) }
        .onChange(of: strictness) { center.saveDefaults(minutes: minutes, strictness: strictness, answers: answers) }
        .onChange(of: answers) { center.saveDefaults(minutes: minutes, strictness: strictness, answers: answers) }
    }
}
