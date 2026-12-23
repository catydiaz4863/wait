import SwiftUI

/// A few one-tap questions after signing in, so wait. fits how you are. Also opened from
/// Profile → About you to change the answers.
struct SetupView: View {
    @Environment(ItemStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var answers: SetupAnswers
    @State private var step = 0
    @State private var addsHours: Schedule?
    @State private var wantsCalendar = true
    @State private var wantsIdeas = UserDefaults.standard.object(forKey: Ideas.enabledKey) as? Bool ?? true
    /// Yes or no to the AI chat. Nothing picked for you: you choose.
    @State private var wantsAI: Bool?
    /// Opened from Profile: starts from your answers and can be closed.
    private let isChanging: Bool

    init(changing: Bool = false) {
        isChanging = changing
        var answers = SetupAnswers.current()
        if !changing { answers.starters = [] }
        _answers = State(initialValue: answers)
        _wantsAI = State(initialValue: changing ? AIConsent.given : nil)
    }

    private enum Step { case ai, planning, plate, hours, starters, day, calendar, ideas }

    /// The hours question only when school or work is on the plate (and none are set yet).
    private var steps: [Step] {
        let hasHours = !answers.plate.isDisjoint(with: [.school, .work]) && (store.schedules.isEmpty || isAddingHours)
        return hasHours ? [.ai, .planning, .plate, .hours, .starters, .day, .calendar, .ideas]
                        : [.ai, .planning, .plate, .starters, .day, .calendar, .ideas]
    }
    @State private var isAddingHours = false

    /// Work and/or school, as picked on the plate.
    private var hoursAreas: [Item.Area] {
        [.work, .school].filter { $0 == .work ? answers.plate.contains(.work) : answers.plate.contains(.school) }
    }

    /// The picked areas that don't have hours yet.
    private var missingHours: [Item.Area] {
        hoursAreas.filter { area in !store.schedules.contains { $0.area == area } }
    }

    private var count: Int { steps.count }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                if step > 0 {
                    Button {
                        step -= 1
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

            ProgressView(value: Double(step + 1), total: Double(count))
                .tint(Theme.primary)
                .padding(.horizontal, 24)

            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    question
                }
                .padding(24)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .animation(.easeInOut(duration: 0.2), value: step)

            Button {
                if steps[min(step, count - 1)] == .calendar {
                    connectCalendar()
                } else if steps[min(step, count - 1)] == .ai {
                    AIConsent.set(wantsAI == true)
                    step += 1
                } else if step < count - 1 {
                    step += 1
                } else {
                    finish()
                }
            } label: {
                Text(step < count - 1 ? "Continue" : "Done")
                    .font(.body.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 15)
                    .background(Theme.primary, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .foregroundStyle(Theme.onPrimary)
            }
            .buttonStyle(.plain)
            .disabled(steps[min(step, count - 1)] == .ai && wantsAI == nil)
            .opacity(steps[min(step, count - 1)] == .ai && wantsAI == nil ? 0.5 : 1)
            .padding(.horizontal, 24)
            .padding(.bottom, 24)
        }
        .background(Theme.background.ignoresSafeArea())
        .sheet(item: $addsHours, onDismiss: {
            // Move on once every area I picked has its hours (work and school both, if both).
            if !store.schedules.isEmpty, missingHours.isEmpty, step < count - 1 { step += 1 }
        }) { schedule in
            ScheduleEditorView(schedule: schedule)
        }
    }

    @ViewBuilder
    private var question: some View {
        switch steps[min(step, count - 1)] {
        case .ai:
            title(AIConsentCopy.title, AIConsentCopy.subtitle)
            AIConsentPoints()
            Choice(label: "✅ Sounds good", detail: "wait. sorts out what you say into plans, to-dos and lists.",
                   isOn: wantsAI == true) {
                wantsAI = true
            }
            Choice(label: "Not now", detail: AIConsentCopy.offDetail, isOn: wantsAI == false) {
                wantsAI = false
            }
        case .planning:
            title("How do you plan?", "No wrong answer. Messy is welcome here.")
            ForEach(SetupAnswers.Planning.allCases) { option in
                Choice(label: option.label, detail: option.detail, isOn: answers.planning == option) {
                    answers.planning = option
                }
            }
        case .plate:
            title("What's on your plate?", "Pick all that apply. School or work gets its own space, so it stays apart.")
            ForEach(SetupAnswers.Plate.allCases) { option in
                Choice(label: option.label, isOn: answers.plate.contains(option), many: true) {
                    toggle(option, in: \.plate)
                    if answers.plate.isEmpty { answers.plate = [.life] }
                }
            }
        case .hours:
            let areas = hoursAreas
            let missing = missingHours
            let words = areas.map { $0 == .work ? "work" : "school" }.joined(separator: " and ")
            title("Add your \(words) hours?",
                  "Optional. wait. plans around them, knows what \"after \(areas.first == .school ? "school" : "work")\" means, and gives you a heads-up when something lands on them. Same every week, changing shifts or a rotation all work.")
            ForEach(store.schedules) { schedule in
                Choice(label: "Added: \(schedule.name)", isOn: true) {
                    addsHours = schedule
                }
            }
            ForEach(missing, id: \.self) { area in
                Choice(label: missing.count > 1 ? "Set up \(area == .work ? "work" : "school") hours" : "Set up now",
                       detail: "Takes a few taps. Or tell wait. later, or send a screenshot.", isOn: false) {
                    isAddingHours = true
                    addsHours = Schedule(name: area.title, area: area)
                }
            }
            if !missing.isEmpty {
                Choice(label: store.schedules.isEmpty ? "Later" : "That's it", detail: store.schedules.isEmpty ? "Any time in Settings → Work & school hours." : nil, isOn: false) {
                    step += 1
                }
            }
        case .starters:
            title("What do you want to keep track of?", "Each one becomes a list. Skip it if none, you can always just mention things later.")
            ForEach(SetupAnswers.Starter.allCases) { option in
                Choice(label: option.label, isOn: answers.starters.contains(option), many: true) {
                    toggle(option, in: \.starters)
                }
            }
        case .day:
            title("Your day?", "So the morning rundown, the evening check-in and the quiet hours land at the right time.")
            ForEach(SetupAnswers.Day.allCases) { option in
                Choice(label: option.label, detail: option.detail, isOn: answers.day == option) {
                    answers.day = option
                }
            }
        case .calendar:
            title("Bring in your calendar? 📅",
                  "Apple Calendar, plus Google or Outlook if they're on this iPhone. Your events show up in wait. so it plans around them.")
            VStack(alignment: .leading, spacing: 8) {
                Text(brand: "👀 **Read only.** wait. never changes or deletes your events.")
                Text(brand: "📱 **Stays on this phone.** Not copied to wait.'s servers.")
                Text("🧩 **Plans around them.** Ideas and free times see them.")
                Text(brand: "🔔 **No double alerts.** wait. only reminds you when your calendar doesn't.")
            }
            .font(.subheadline)
            .foregroundStyle(Theme.text)
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            Choice(label: "📅 Yes, connect my calendar", detail: "Your iPhone asks next. Pick calendars any time in Settings.",
                   isOn: wantsCalendar) {
                wantsCalendar = true
            }
            Choice(label: "Not now", detail: "Any time in Settings → Calendars.", isOn: !wantsCalendar) {
                wantsCalendar = false
            }
        case .ideas:
            title("Want ideas on free days? ✨",
                  "When you have a few free hours, pick a mood and get one idea at a time from your own lists and to-dos.")
            IdeasPreview()
            Choice(label: "✨ Yes, give me ideas", detail: "Only on free days. Every day is in Settings → How you plan.",
                   isOn: wantsIdeas) {
                wantsIdeas = true
            }
            Choice(label: "Not now", detail: "Off. You can turn it on later in Settings → How you plan.",
                   isOn: !wantsIdeas) {
                wantsIdeas = false
            }
        }
    }

    private func title(_ text: String, _ subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(text)
                .font(.title.weight(.bold))
                .foregroundStyle(Theme.text)
            Text(subtitle)
                .font(.body)
                .foregroundStyle(Theme.secondaryText)
        }
        .padding(.bottom, 4)
    }

    private func toggle<T: Hashable>(_ option: T, in path: WritableKeyPath<SetupAnswers, Set<T>>) {
        if answers[keyPath: path].contains(option) {
            answers[keyPath: path].remove(option)
        } else {
            answers[keyPath: path].insert(option)
        }
    }

    /// Yes: the iPhone asks (only the first time), then on to the next question either way.
    private func connectCalendar() {
        guard wantsCalendar else {
            step += 1
            return
        }
        Task {
            let phone = CalendarService.shared
            if phone.hasAccess {
                phone.prefs.on = true
            } else {
                await phone.connect()
            }
            step += 1
        }
    }

    private func finish() {
        SetupAnswers.apply(answers, store: store)
        UserDefaults.standard.set(wantsIdeas, forKey: Ideas.enabledKey)
        UserDefaults.standard.set((wantsIdeas ? Ideas.ShowMode.freeDays : .off).rawValue, forKey: Ideas.showKey)
        UserDefaults.standard.set(!wantsIdeas, forKey: Ideas.notNowKey)
        Haptics.success()
        if isChanging { dismiss() }
    }
}

/// One answer: a big tappable row.
private struct Choice: View {
    let label: String
    var detail: String?
    let isOn: Bool
    var many = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(label)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(Theme.text)
                    if let detail {
                        Text(detail)
                            .font(.footnote)
                            .foregroundStyle(Theme.secondaryText)
                    }
                }
                Spacer()
                Image(systemName: isOn ? (many ? "checkmark.square.fill" : "checkmark.circle.fill") : (many ? "square" : "circle"))
                    .font(.title3)
                    .foregroundStyle(isOn ? Theme.primary : Theme.secondaryText.opacity(0.5))
            }
            .padding(16)
            .background(Theme.surfaceSecondary, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(isOn ? Theme.primary : .clear, lineWidth: 2)
            }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// "How it looks": a still picture of the ✨ button and one idea, for the setup step.
private struct IdeasPreview: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("HOW IT LOOKS")
                .font(.caption.weight(.bold))
                .tracking(0.6)
                .foregroundStyle(Theme.secondaryText)
            Text("✨ What should I do?")
                .font(.subheadline.weight(.bold))
                .foregroundStyle(Theme.primary)
                .padding(.horizontal, 14)
                .frame(minHeight: 36)
                .background(WhatNowSheet.sparkle, in: Capsule())
            HStack(spacing: 8) {
                ForEach([Ideas.Mood.social, .chores, .meTime]) { mood in
                    Text(mood.label)
                        .font(.footnote.weight(.semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .padding(.horizontal, 8)
                        .frame(maxWidth: .infinity, minHeight: 32)
                        .background(mood == .chores ? Theme.primary : Theme.primarySoft, in: Capsule())
                        .foregroundStyle(mood == .chores ? Theme.onPrimary : Theme.primary)
                }
            }
            VStack(alignment: .leading, spacing: 2) {
                Text("Go grocery shopping")
                    .font(.subheadline.weight(.semibold))
                Text("Takes about 1 hour · Groceries · eggs, milk +10")
                    .font(.caption)
                    .foregroundStyle(Theme.secondaryText)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(WhatNowSheet.sparkle, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .foregroundStyle(Theme.text)
        .padding(16)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Example: tap What should I do, pick Chores, and it suggests going grocery shopping.")
    }
}
