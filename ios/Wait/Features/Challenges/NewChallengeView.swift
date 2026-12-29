import SwiftUI

/// Starting a challenge (mockup: Pick, Start, Invite). One page: which habit, how to win,
/// how long, the stakes, my own goal, and who's in. Hosting comes with Plus; joining is free.
struct NewChallengeView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(ItemStore.self) private var store
    @State private var draft: ChallengeDraft
    @State private var friends = Friends.shared
    @State private var challenges = Challenges.shared
    @State private var membership = Membership.shared
    @State private var busy = false
    @State private var problem: String?
    /// "📅 Pick a date": the calendar is open.
    @State private var pickingDate = false
    @State private var pickedDate = Date()
    let onMade: (Challenge) -> Void

    init(draft: ChallengeDraft = ChallengeDraft(), onMade: @escaping (Challenge) -> Void = { _ in }) {
        _draft = State(initialValue: draft)
        self.onMade = onMade
    }

    /// Ideas beyond the gym, from the brainstorm.
    struct Idea: Identifiable {
        let name: String
        let emoji: String
        let goal: Int
        var id: String { name }
    }

    static let ideas = [
        Idea(name: "Gym", emoji: "🏋️", goal: 3), Idea(name: "Read", emoji: "📖", goal: 5),
        Idea(name: "Homework on time", emoji: "📚", goal: 5), Idea(name: "Cook at home", emoji: "🍳", goal: 4),
        Idea(name: "Go for a walk", emoji: "🚶", goal: 5), Idea(name: "Water the plants", emoji: "🪴", goal: 7),
        Idea(name: "No phone in bed", emoji: "📵", goal: 5), Idea(name: "Stretch", emoji: "🧘", goal: 3),
    ]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    PlanHero(title: draft.title.isEmpty ? "New challenge" : draft.title, emoji: draft.emoji,
                             subtitle: heroLine)
                    habitCard
                    modeCard
                    lengthCard
                    stakesCard
                    goalCard
                    friendsCard
                    if !membership.hasPlus {
                        Text("Hosting a challenge comes with Plus. Friends join for free, and their proof photos are on you while it runs.")
                            .font(.footnote).foregroundStyle(Theme.secondaryText)
                    }
                    if let problem {
                        Text(problem).font(.footnote).foregroundStyle(Theme.error)
                    }
                    Button {
                        Task { await send() }
                    } label: {
                        if busy { ProgressView().tint(.white) } else { Text(draft.invite.isEmpty ? "Pick a friend first" : "🏆 Send the challenge") }
                    }
                    .buttonStyle(FunButtonStyle())
                    .disabled(busy || !canSend)
                    .opacity(canSend ? 1 : 0.6)
                    .padding(.top, 4)
                }
                .padding(16)
            }
            .background(Theme.background)
            .navigationTitle("Challenge a friend")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
            .task { await friends.load() }
        }
        .tint(Theme.primary)
    }

    private var canSend: Bool {
        !draft.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !draft.invite.isEmpty
    }

    /// "6 weeks · starts Mon, Jan 4".
    private var heroLine: String {
        let start = Self.dateText(draft.startsOn(now: Date(), timeZone: .current))
        return "\(draft.weeks) \(draft.weeks == 1 ? "week" : "weeks") · starts \(start)"
    }

    // MARK: - Cards

    private var habitCard: some View {
        PlanCard(title: "What's the habit?") {
            if !store.habits.isEmpty {
                Text("YOUR HABITS").font(.caption.weight(.bold)).tracking(0.5).foregroundStyle(Theme.secondaryText)
                FlowLayout(spacing: 6) {
                    ForEach(store.habits) { habit in
                        PlanChip(text: "\(habit.emoji) \(habit.name)", selected: draft.habitId == habit.id) {
                            draft.habitId = habit.id
                            draft.title = habit.name
                            draft.emoji = habit.emoji
                            draft.goal = habit.perWeek
                        }
                    }
                }
            }
            Text("OR SOMETHING NEW").font(.caption.weight(.bold)).tracking(0.5).foregroundStyle(Theme.secondaryText)
            FlowLayout(spacing: 6) {
                ForEach(Self.ideas.filter { idea in !store.habits.contains { $0.name.localizedCaseInsensitiveCompare(idea.name) == .orderedSame } }) { idea in
                    PlanChip(text: "\(idea.emoji) \(idea.name)", selected: draft.habitId == nil && draft.title == idea.name) {
                        draft.habitId = nil
                        draft.title = idea.name
                        draft.emoji = idea.emoji
                        draft.goal = idea.goal
                    }
                }
            }
            HStack(spacing: 8) {
                TextField("🏆", text: $draft.emoji)
                    .frame(width: 44)
                    .multilineTextAlignment(.center)
                    .onChange(of: draft.emoji) { _, text in
                        if let first = text.first, text.count > 1 { draft.emoji = String(first) }
                    }
                TextField("Name it", text: Binding(get: { draft.title }, set: { text in
                    draft.title = String(text.prefix(40))
                    // Typing a new name means a new habit (one is made for me).
                    if let id = draft.habitId, store.habits.first(where: { $0.id == id })?.name != draft.title { draft.habitId = nil }
                }))
                .font(.body.weight(.semibold))
            }
            .padding(10)
            .background(Theme.surfaceSecondary, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            Text(draft.habitId == nil
                 ? "It becomes one of your habits, so logging it on Home counts here too."
                 : "Logging this habit counts for the challenge. Friends pick their own habit and goal.")
                .font(.caption).foregroundStyle(Theme.secondaryText)
        }
    }

    private var modeCard: some View {
        PlanCard(title: "How do you win a week?") {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                ForEach(Challenge.Mode.allCases) { mode in
                    ChoiceTile(icon: mode.emoji, title: mode.title, detail: mode.detail, selected: draft.mode == mode) {
                        draft.mode = mode
                    }
                }
            }
            if draft.mode == .team {
                Stepper(value: $draft.teamWeeks, in: 1...draft.weeks) {
                    Text("The treat when the team makes \(min(draft.teamWeeks, draft.weeks)) of \(draft.weeks) weeks")
                        .font(.subheadline)
                }
            }
        }
    }

    private var lengthCard: some View {
        let now = Date()
        let choices = ChallengeDraft.startChoices(now: now, timeZone: .current)
        return PlanCard(title: "When?") {
            Text("HOW LONG").font(.caption.weight(.bold)).tracking(0.5).foregroundStyle(Theme.secondaryText)
            FlowLayout(spacing: 6) {
                ForEach(ChallengeDraft.weekChoices, id: \.self) { weeks in
                    PlanChip(text: "\(weeks) weeks", selected: draft.weeks == weeks) {
                        draft.weeks = weeks
                        draft.teamWeeks = min(draft.teamWeeks, weeks)
                    }
                }
            }
            Text("STARTS ON").font(.caption.weight(.bold)).tracking(0.5).foregroundStyle(Theme.secondaryText)
            FlowLayout(spacing: 6) {
                ForEach(choices, id: \.self) { ahead in
                    PlanChip(text: startLabel(ahead, now: now), selected: draft.startWeeks == ahead && !pickingDate) {
                        draft.startWeeks = ahead
                        pickingDate = false
                    }
                }
                let later = !choices.contains(draft.startWeeks)
                PlanChip(text: later && !pickingDate ? "📅 \(startLabel(draft.startWeeks, now: now))" : "📅 Pick a date",
                         selected: later || pickingDate) {
                    if !pickingDate, let start = ChallengeDays.localDate(draft.startsOn(now: now, timeZone: .current), calendar: .current) {
                        pickedDate = start
                    }
                    pickingDate.toggle()
                }
            }
            .onAppear { if draft.startWeeks < (choices.first ?? 1) { draft.startWeeks = choices.first ?? 1 } }
            if pickingDate {
                DatePicker("Starts", selection: $pickedDate, in: Self.pickRange(now: now), displayedComponents: .date)
                    .datePickerStyle(.graphical)
                    .tint(Theme.primary)
                    .onChange(of: pickedDate) { _, date in
                        draft.startWeeks = ChallengeDraft.weeksAhead(toStart: ChallengeDays.key(date, timeZone: .current),
                                                                     now: now, timeZone: .current)
                    }
                if ChallengeDays.key(pickedDate, timeZone: .current) != draft.startsOn(now: now, timeZone: .current) {
                    Text("Challenges start on a Monday, so this one starts \(Self.dateText(draft.startsOn(now: now, timeZone: .current))).")
                        .font(.caption).foregroundStyle(Theme.secondaryText)
                }
                Button("Done") { pickingDate = false }
                    .font(.subheadline.weight(.semibold))
            }
            // The whole thing, in plain dates.
            HStack(spacing: 8) {
                Image(systemName: "calendar").foregroundStyle(Theme.primary)
                Text("\(Self.dateText(draft.startsOn(now: now, timeZone: .current))) to \(Self.dateText(draft.endsOn(now: now, timeZone: .current)))")
                    .font(.subheadline.weight(.semibold))
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.surfaceSecondary, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            Text("Weeks run Monday to Sunday. Each week's result comes the next Monday at 9 AM, so a Sunday-night check-in still counts.")
                .font(.caption).foregroundStyle(Theme.secondaryText)
        }
    }

    /// "This week", "Mon, Dec 28", with "tomorrow" when it is.
    private func startLabel(_ ahead: Int, now: Date) -> String {
        if ahead == 0 { return "This week" }
        let day = ChallengeDraft.monday(ahead, now: now, timeZone: .current)
        let text = Self.dateText(day)
        return day == ChallengeDays.add(ChallengeDays.key(now, timeZone: .current), 1) ? "Tomorrow, \(text)" : text
    }

    /// Tomorrow to 6 months out.
    static func pickRange(now: Date) -> ClosedRange<Date> {
        let calendar = Calendar.current
        let start = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)) ?? now
        let end = calendar.date(byAdding: .day, value: 7 * ChallengeDraft.maxStartWeeks - 1, to: start) ?? start
        return start...end
    }

    /// "Mon, Dec 28".
    static func dateText(_ day: String) -> String {
        ChallengeDays.date(day)?.formatted(Date.FormatStyle(timeZone: TimeZone(identifier: "UTC")!).weekday(.abbreviated).month(.abbreviated).day()) ?? day
    }

    private var stakesCard: some View {
        PlanCard(title: draft.mode == .team ? "The treat" : "What's on the line?") {
            if draft.mode != .team {
                stake("EACH WEEK", text: $draft.weeklyStake, example: ChallengeDraft.weeklyExample)
            }
            stake(draft.mode == .team ? "WHEN THE TEAM MAKES IT" : "AT THE END", text: $draft.finalStake,
                  example: draft.mode == .team ? ChallengeDraft.teamExample : ChallengeDraft.finalExample)
            Text("Optional, and just for fun. Type anything. The app keeps score and reminds; no money goes through it.")
                .font(.caption).foregroundStyle(Theme.secondaryText)
        }
    }

    /// A field to type in, showing a faded example until something's typed.
    private func stake(_ label: String, text: Binding<String>, example: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(label).font(.caption.weight(.bold)).tracking(0.5).foregroundStyle(Theme.secondaryText)
            HStack(spacing: 8) {
                TextField(label, text: Binding(get: { text.wrappedValue }, set: { text.wrappedValue = String($0.prefix(80)) }),
                          prompt: Text(example).foregroundStyle(Theme.secondaryText.opacity(0.6)))
                Image(systemName: "pencil").foregroundStyle(Theme.secondaryText).accessibilityHidden(true)
            }
            .padding(12)
            .background(Theme.surfaceSecondary, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.inputBorder))
        }
    }

    private var goalCard: some View {
        PlanCard(title: "Your goal") {
            Stepper(value: $draft.goal, in: 1...7) {
                Text("\(draft.goal) \(draft.goal == 1 ? "day" : "days") a week").font(.body.weight(.semibold))
            }
            Text("Everyone sets their own when they join, so it's fair even if you go more often.")
                .font(.caption).foregroundStyle(Theme.secondaryText)
        }
    }

    private var friendsCard: some View {
        PlanCard(title: "Who's in?") {
            if friends.friends.isEmpty {
                Text("No friends yet. Add them with their code in You.")
                    .font(.subheadline).foregroundStyle(Theme.secondaryText)
            } else {
                FlowLayout(spacing: 4) {
                    ForEach(friends.friends) { friend in
                        FriendToggle(friend: friend, on: draft.invite.contains(friend.id)) {
                            if draft.invite.contains(friend.id) {
                                draft.invite.remove(friend.id)
                            } else if draft.invite.count < 7 {
                                draft.invite.insert(friend.id)
                            }
                        }
                    }
                }
                Text("Up to 8 people in all. They get a notification and pick their own goal.")
                    .font(.caption).foregroundStyle(Theme.secondaryText)
            }
        }
    }

    // MARK: - Sending

    private func send() async {
        busy = true
        problem = nil
        defer { busy = false }
        var sending = draft
        // No habit picked: use mine with that name ("Gym"), else make one, so logging it
        // anywhere counts. (A second "Gym" meant logging the first one never counted.)
        let made: Habit?
        if sending.habitId == nil, let same = ChallengeSync.sameName(sending.title, in: store.habits) {
            sending.habitId = same.id
            made = nil
        } else if sending.habitId == nil {
            made = store.addHabit(name: sending.title, emoji: sending.emoji, perWeek: sending.goal)
            sending.habitId = made?.id
        } else {
            made = nil
        }
        do {
            let challenge = try await challenges.create(sending)
            Haptics.success()
            onMade(challenge)
            dismiss()
        } catch {
            if let made { store.deleteHabit(made) }
            problem = error.localizedDescription
        }
    }
}
