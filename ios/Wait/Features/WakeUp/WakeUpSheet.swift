import SwiftUI

/// Setting up (or changing) the wake-up for one plan (41.1–41.3): when the alarm goes
/// off, and whether wait. stays with me after it. By default it's just the alarm.
struct WakeUpSheet: View {
    let itemId: String

    @Environment(ItemStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var center = WakeUpCenter.shared
    @State private var wakeAt = Date()
    @State private var minutes = WakeUp.defaultMinutes
    @State private var stay = WakeUp.firstStay
    @State private var strictness = WakeStrictness.regular
    @State private var answers = WakeAnswerStyle.buttonsFirst
    @State private var headsUp = false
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
                        HStack(spacing: 12) {
                            Text("⏰").font(.title)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("\(item.title) · \(start.formatted(.dateTime.weekday(.abbreviated).hour().minute()))")
                                    .font(.body.weight(.bold))
                                Text("A real alarm with its own sound, even on silent")
                                    .font(.caption)
                                    .foregroundStyle(Theme.secondaryText)
                            }
                        }
                        DatePicker("Wake me at", selection: $wakeAt,
                                   in: ...start, displayedComponents: [.hourAndMinute])
                            .fontWeight(.semibold)
                        WakeStayControls(minutes: $minutes, stay: $stay, strictness: $strictness,
                                         headsUp: $headsUp, dimsWhenOff: false)
                    } footer: {
                        if minutes == 0 {
                            Text("It rings at \(wakeAt.formatted(date: .omitted, time: .shortened)). Tap **I'm up** (or stop it like any alarm) and that's it. No questions.")
                        } else {
                            Text(strictness.detail)
                        }
                    }

                    if minutes > 0 {
                        Section {
                        } footer: {
                            Text("Changes here are for this wake-up. Your usual choice lives in Settings › Notifications › Wake-ups.")
                        }
                    }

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
            .navigationTitle("Wake-up")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                        .fontWeight(.semibold)
                        .disabled(item?.startAt == nil || !WakeAlarms.isSupported)
                }
            }
            .onAppear(perform: load)
        }
        .overlay { StayHeadsUpOverlay(isShown: $headsUp, minutes: $minutes, stay: stay) }
        .tint(Theme.primary)
    }

    private func load() {
        guard !loaded, let item, let start = item.startAt else { return }
        loaded = true
        wakeAt = wake?.wakeAt ?? WakeUps.defaultWakeAt(for: start, calendar: .current)
        minutes = WakeUp.clamped(wake?.minutes ?? center.lastMinutes)
        stay = minutes > 0 ? minutes : center.lastStay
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
                             ? "A real alarm, even on silent"
                             : wake!.minutes == 0 ? "Just the alarm" : "Then \(wake!.minutes) minutes of check-ins")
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
                    .presentationDetents([.large])
            }
        }
    }
}

/// Stay with me (41.1–41.3, 41.7): the switch, then how long and how pushy. Turning it
/// on the first time shows the heads-up (41.2) before anything changes.
struct WakeStayControls: View {
    @Binding var minutes: Int
    /// The length it gets when turned on (kept while it's off).
    @Binding var stay: Int
    @Binding var strictness: WakeStrictness
    @Binding var headsUp: Bool
    /// The defaults page shows the choices faded while it's off; one wake-up hides them.
    var dimsWhenOff: Bool

    var body: some View {
        Toggle(isOn: Binding(get: { minutes > 0 }, set: turn)) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Stay with me").fontWeight(.semibold)
                Text(minutes > 0 ? "Checks in until you're really up" : "Off: just the alarm")
                    .font(.caption)
                    .foregroundStyle(Theme.secondaryText)
            }
        }
        if minutes > 0 || dimsWhenOff {
            VStack(alignment: .leading, spacing: 8) {
                Text("For how long").fontWeight(.semibold)
                Picker("For how long", selection: Binding(
                    get: { minutes > 0 ? minutes : stay },
                    set: { stay = $0; if minutes > 0 { minutes = $0 } })) {
                    ForEach(WakeUp.stayChoices, id: \.self) { Text("\($0) min").tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                Text("How pushy").fontWeight(.semibold).padding(.top, 4)
                Picker("How pushy", selection: $strictness) {
                    ForEach([WakeStrictness.light, .regular, .strict]) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }
            .padding(.vertical, 4)
            .opacity(minutes > 0 ? 1 : 0.45)
            .disabled(minutes == 0)
        }
    }

    private func turn(_ on: Bool) {
        if on {
            if WakeStay.sawHeadsUp {
                minutes = stay
            } else {
                headsUp = true
            }
        } else {
            if minutes > 0 { stay = minutes }
            minutes = 0
        }
        Haptics.tap()
    }
}

enum WakeStay {
    static let headsUpKey = "wakeStayHeadsUpSeen"
    static var sawHeadsUp: Bool { UserDefaults.standard.bool(forKey: headsUpKey) }
}

/// 41.2: what Stay with me does, before it's on. Got it turns it on; Never mind leaves it off.
struct StayHeadsUpOverlay: View {
    @Binding var isShown: Bool
    @Binding var minutes: Int
    let stay: Int

    var body: some View {
        if isShown {
            ZStack {
                Color.black.opacity(0.45).ignoresSafeArea()
                    .onTapGesture { close(on: false) }
                VStack(spacing: 12) {
                    Text("🤝").font(.system(size: 34))
                    Text("Stay with me keeps checking in")
                        .font(.title3.weight(.heavy))
                        .multilineTextAlignment(.center)
                    VStack(alignment: .leading, spacing: 10) {
                        Text(brand: "After the alarm, wait. sends you a few quick questions so you don't fall back asleep.")
                        VStack(alignment: .leading, spacing: 4) {
                            Text("• Answer each one: tap a button or type a word")
                            Text("• Skip one and the alarm rings again")
                            Text("• Done in 5, 10 or 15 minutes, your pick")
                            Text("• **End**, top left, stops it anytime")
                        }
                    }
                    .font(.subheadline)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Button {
                        close(on: true)
                    } label: {
                        Text("Got it, turn it on")
                            .font(.body.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(Theme.primary, in: Capsule())
                            .foregroundStyle(Theme.onPrimary)
                    }
                    .buttonStyle(.plain)
                    Button {
                        close(on: false)
                    } label: {
                        Text("Never mind")
                            .font(.body.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(Theme.surfaceSecondary, in: Capsule())
                            .foregroundStyle(Theme.text)
                    }
                    .buttonStyle(.plain)
                }
                .padding(20)
                .background(Theme.surface, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                .shadow(color: .black.opacity(0.3), radius: 20, y: 8)
                .padding(.horizontal, 28)
            }
            .transition(.opacity)
        }
    }

    private func close(on: Bool) {
        if on {
            UserDefaults.standard.set(true, forKey: WakeStay.headsUpKey)
            minutes = stay
            Haptics.success()
        }
        withAnimation { isShown = false }
    }
}

/// Settings › Notifications › Wake-ups (41.7): my usual choice, and a practice run.
struct WakeUpDefaultsView: View {
    @State private var center = WakeUpCenter.shared
    @AppStorage(WakeUps.offersKey) private var offers = true
    @State private var minutes = WakeUp.defaultMinutes
    @State private var stay = WakeUp.firstStay
    @State private var strictness = WakeStrictness.regular
    @State private var headsUp = false
    @State private var loaded = false
    @State private var practiceSet: Bool?

    var body: some View {
        Form {
            Section {
                Toggle(isOn: $offers) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Offer a wake-up").fontWeight(.semibold)
                        Text("The night before an early, important plan")
                            .font(.caption)
                            .foregroundStyle(Theme.secondaryText)
                    }
                }
                WakeStayControls(minutes: $minutes, stay: $stay, strictness: $strictness,
                                 headsUp: $headsUp, dimsWhenOff: true)
            } footer: {
                Text(minutes > 0 ? strictness.detail : "These show once Stay with me is on.")
            }
            Section {
                Button {
                    Task {
                        save()
                        practiceSet = await center.practice()
                        if practiceSet == true { Haptics.success() } else { Haptics.light() }
                    }
                } label: {
                    LabeledContent {
                        Text(practiceSet == true ? "Set ✓" : "In 1 min ›")
                            .foregroundStyle(Theme.primary)
                            .fontWeight(.semibold)
                    } label: {
                        Text("Practice a wake-up").fontWeight(.semibold).foregroundStyle(Theme.text)
                    }
                }
            } footer: {
                if practiceSet == false {
                    Text(brand: "wait. isn't allowed to set alarms (needs iOS 26). Check Settings → wait. → Alarms.")
                } else if practiceSet == true {
                    Text("Lock your phone to see it like in the morning.")
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .navigationTitle("Wake-ups")
        .navigationBarTitleDisplayMode(.inline)
        .overlay { StayHeadsUpOverlay(isShown: $headsUp, minutes: $minutes, stay: stay) }
        .onAppear {
            guard !loaded else { return }
            loaded = true
            minutes = center.lastMinutes
            stay = center.lastStay
            strictness = center.lastStrictness
        }
        .onChange(of: minutes) { save() }
        .onChange(of: stay) { save() }
        .onChange(of: strictness) { save() }
        .onChange(of: offers) { NotificationScheduler.shared.reschedule(items: ItemStore.shared.items) }
    }

    private func save() {
        // The length is kept even while it's off, for next time.
        center.saveDefaults(minutes: stay, strictness: strictness, answers: center.lastAnswers)
        center.saveDefaults(minutes: minutes, strictness: strictness, answers: center.lastAnswers)
    }
}
