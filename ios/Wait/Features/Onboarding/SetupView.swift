import SwiftUI
import UserNotifications

/// Two screens after your name, so wait. fits how you are: "Make it yours" (how you plan,
/// what's on your plate, your day, starter lists, all on one page with good defaults
/// picked), then "Last thing" (the AI yes or no, and check-ins, calendar and ideas as
/// switches). Profile → About you opens just the first page, to change the answers.
struct SetupView: View {
    @Environment(ItemStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var answers: SetupAnswers
    @State private var step = Step.yours
    /// Yes or no to the AI chat. Nothing picked for you: you choose.
    @State private var wantsAI: Bool?
    @State private var wantsNotifications = true
    @State private var wantsCalendar = true
    @State private var wantsIdeas = UserDefaults.standard.object(forKey: Ideas.enabledKey) as? Bool ?? true
    /// iPhone hasn't been asked about notifications yet (else the switch isn't shown).
    @State private var asksNotifications = true
    @State private var isFinishing = false
    @State private var showsAIDetails = false
    /// Opened from Profile: starts from your answers and can be closed.
    private let isChanging: Bool

    private enum Step { case yours, last }

    init(changing: Bool = false) {
        isChanging = changing
        var answers = SetupAnswers.current()
        if !changing { answers.starters = [.groceries] }
        _answers = State(initialValue: answers)
        _wantsAI = State(initialValue: changing ? AIConsent.given : nil)
    }

    private var isLast: Bool { isChanging || step == .last }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                if step == .last {
                    Button {
                        withAnimation(.easeInOut(duration: 0.2)) { step = .yours }
                    } label: {
                        Image(systemName: "chevron.left")
                            .font(.body.weight(.semibold))
                    }
                    .accessibilityLabel("Back")
                }
                Spacer()
                if isChanging {
                    Button("Cancel") { dismiss() }
                }
            }
            .foregroundStyle(Theme.secondaryText)
            .frame(height: 44)
            .padding(.horizontal, 20)

            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    switch step {
                    case .yours: yours
                    case .last: last
                    }
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            Button(action: next) {
                ZStack {
                    Text(isChanging ? "Done" : step == .yours ? "Continue" : "Start using wait.")
                        .opacity(isFinishing ? 0 : 1)
                    if isFinishing { ProgressView().tint(Theme.onPrimary) }
                }
                .font(.body.weight(.semibold))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 15)
                .background(Theme.primary, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .foregroundStyle(Theme.onPrimary)
            }
            .buttonStyle(.plain)
            .disabled(blocked)
            .opacity(blocked ? 0.5 : 1)
            .padding(.horizontal, 24)
            .padding(.bottom, 24)
            .padding(.top, 8)
        }
        .background(Theme.background.ignoresSafeArea())
        .task {
            asksNotifications = await NotificationManager.shared.authorizationStatus() == .notDetermined
        }
    }

    /// The last screen waits for a yes or no to AI.
    private var blocked: Bool { isFinishing || (step == .last && !isChanging && wantsAI == nil) }

    // MARK: - Make it yours

    @ViewBuilder
    private var yours: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(isChanging ? "About you" : "Make it yours")
                .font(.largeTitle.weight(.bold))
                .foregroundStyle(Theme.text)
            Text("Tap to change. It's all in Settings later too.")
                .foregroundStyle(Theme.secondaryText)
        }

        group("How do you plan?", footer: answers.planning.detail) {
            ForEach(SetupAnswers.Planning.allCases) { option in
                SetupChip(label: option.label, isOn: answers.planning == option) { answers.planning = option }
            }
        }
        group("What's on your plate?", footer: answers.areasOn ? "School and work get their own space, so they stay apart." : nil) {
            ForEach(SetupAnswers.Plate.allCases) { option in
                SetupChip(label: option.label, isOn: answers.plate.contains(option)) {
                    toggle(option, in: \.plate)
                    if answers.plate.isEmpty { answers.plate = [.life] }
                }
            }
        }
        group("Your day", footer: answers.day.detail) {
            ForEach(SetupAnswers.Day.allCases) { option in
                SetupChip(label: option.label, isOn: answers.day == option) { answers.day = option }
            }
        }
        if !isChanging {
            group("Start with these lists", footer: "Or none. You can always just mention things later.") {
                ForEach(SetupAnswers.Starter.allCases) { option in
                    SetupChip(label: option.label, isOn: answers.starters.contains(option)) {
                        toggle(option, in: \.starters)
                    }
                }
            }
        }
    }

    private func group<Chips: View>(_ title: String, footer: String?, @ViewBuilder chips: () -> Chips) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title.uppercased())
                .font(.caption.weight(.bold))
                .tracking(0.6)
                .foregroundStyle(Theme.secondaryText)
            FlowLayout(spacing: 8) { chips() }
            if let footer {
                Text(footer)
                    .font(.footnote)
                    .foregroundStyle(Theme.secondaryText)
            }
        }
    }

    // MARK: - Last thing

    @ViewBuilder
    private var last: some View {
        Text("Last thing")
            .font(.largeTitle.weight(.bold))
            .foregroundStyle(Theme.text)

        VStack(alignment: .leading, spacing: 10) {
            Text(AIConsentCopy.title)
                .font(.headline)
                .foregroundStyle(Theme.text)
            Text(AIConsentCopy.subtitle)
                .font(.subheadline)
                .foregroundStyle(Theme.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
            Button(showsAIDetails ? "Less" : "What gets sent?") {
                withAnimation(.easeInOut(duration: 0.2)) { showsAIDetails.toggle() }
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Theme.primary)
            if showsAIDetails { AIConsentPoints() }
            HStack(spacing: 8) {
                aiButton("✅ Sounds good", yes: true)
                aiButton("Not now", yes: false)
            }
            if wantsAI == false {
                Text(AIConsentCopy.offDetail)
                    .font(.footnote)
                    .foregroundStyle(Theme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(16)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))

        VStack(spacing: 8) {
            if asksNotifications {
                SetupSwitch(emoji: "🔔", title: "Check-ins", detail: "Reminders you answer right from your lock screen.", isOn: $wantsNotifications)
            }
            SetupSwitch(emoji: "📅", title: "Your calendar", detail: "Apple Calendar, plus Google or Outlook if they're on this iPhone. Read only, and it stays on this phone.", isOn: $wantsCalendar)
            SetupSwitch(emoji: "✨", title: "Ideas on free days", detail: "One idea at a time from your own lists, when you have a few free hours.", isOn: $wantsIdeas)
        }
        Text("iPhone asks next for each one that's on. Change any of them in Settings.")
            .font(.footnote)
            .foregroundStyle(Theme.secondaryText)
    }

    private func aiButton(_ label: String, yes: Bool) -> some View {
        let picked = wantsAI == yes
        return Button {
            withAnimation(.easeInOut(duration: 0.15)) { wantsAI = yes }
            Haptics.light()
        } label: {
            Text(label)
                .font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .background(picked ? Theme.primary : Theme.surfaceSecondary,
                            in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .foregroundStyle(picked ? Theme.onPrimary : Theme.text)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(picked ? .isSelected : [])
    }

    // MARK: - Moving on

    private func next() {
        if isChanging {
            var saved = answers
            saved.starters = []  // lists come from first setup only; never bring back one I deleted
            SetupAnswers.apply(saved, store: store)
            Haptics.success()
            dismiss()
        } else if step == .yours {
            Haptics.tap()
            withAnimation(.easeInOut(duration: 0.2)) { step = .last }
        } else {
            finish()
        }
    }

    private func toggle<T: Hashable>(_ option: T, in path: WritableKeyPath<SetupAnswers, Set<T>>) {
        if answers[keyPath: path].contains(option) {
            answers[keyPath: path].remove(option)
        } else {
            answers[keyPath: path].insert(option)
        }
    }

    /// Saves everything, then lets iPhone ask for what's switched on, one at a time.
    private func finish() {
        guard let wantsAI else { return }
        isFinishing = true
        AIConsent.set(wantsAI)
        UserDefaults.standard.set(wantsIdeas, forKey: Ideas.enabledKey)
        UserDefaults.standard.set((wantsIdeas ? Ideas.ShowMode.freeDays : .off).rawValue, forKey: Ideas.showKey)
        UserDefaults.standard.set(!wantsIdeas, forKey: Ideas.notNowKey)
        UserDefaults.standard.set(asksNotifications && !wantsNotifications, forKey: SetupAnswers.notificationsOffKey)
        Task {
            if asksNotifications && wantsNotifications {
                _ = await NotificationManager.shared.requestPermission()
            }
            if wantsCalendar {
                let phone = CalendarService.shared
                if phone.hasAccess {
                    phone.prefs.on = true
                } else {
                    await phone.connect()
                }
            }
            // New here: the first-visit hints and the Home starter card are for you.
            FreshStart.begin()
            SetupAnswers.apply(answers, store: store)
            Haptics.success()
            isFinishing = false
        }
    }
}

/// One answer: a chip that's outlined when picked.
private struct SetupChip: View {
    let label: String
    let isOn: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(label)
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 13)
                .padding(.vertical, 9)
                .background(isOn ? Theme.primarySoft : Theme.surface, in: Capsule())
                .overlay(Capsule().strokeBorder(isOn ? Theme.primary : .clear, lineWidth: 2))
                .foregroundStyle(isOn ? Theme.onPrimarySoft : Theme.text)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// One thing to turn on, already on.
private struct SetupSwitch: View {
    let emoji: String
    let title: String
    let detail: String
    @Binding var isOn: Bool

    var body: some View {
        Toggle(isOn: $isOn) {
            HStack(alignment: .top, spacing: 12) {
                Text(emoji).font(.title3)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(Theme.text)
                    Text(detail)
                        .font(.footnote)
                        .foregroundStyle(Theme.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .tint(Theme.primary)
        .padding(14)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}
