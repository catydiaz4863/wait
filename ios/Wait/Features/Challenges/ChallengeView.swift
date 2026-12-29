import SwiftUI

/// One challenge (mockup: Invite, Scoreboard). An invite asks for my goal and habit; once
/// it runs, this week's board shows where everyone is, day by day, with a 👋 nudge.
/// Never shames: no red, no "you missed", nothing goes down.
struct ChallengeView: View {
    let id: String

    @Environment(\.dismiss) private var dismiss
    @Environment(ItemStore.self) private var store
    @State private var challenges = Challenges.shared
    @State private var busy = false
    @State private var problem: String?
    @State private var confirmLeave = false
    @State private var inviting = false
    @State private var rematch: ChallengeDraft?
    @AppStorage(ChallengeReminders.offKey) private var remindersOff = false

    var body: some View {
        NavigationStack {
            Group {
                if let challenge = challenges.challenge(id) {
                    content(challenge)
                } else if challenges.isAvailable, challenges.isLoading || !challenges.hasLoaded {
                    // Opened from a notification before the app had it: it's on its way.
                    ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ContentUnavailableView("That challenge isn't there anymore", systemImage: "trophy")
                }
            }
            .background(Theme.background)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            .refreshable { await challenges.load() }
        }
        .tint(Theme.primary)
    }

    private var me: String? { challenges.myId }

    private func content(_ challenge: Challenge) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                PlanHero(title: challenge.title, emoji: challenge.emoji.isEmpty ? "🏆" : challenge.emoji,
                         subtitle: "\(challenge.mode.emoji) \(challenge.mode.title) · \(challenge.whenText)") {
                    if !challenge.weeklyStake.isEmpty, challenge.mode != .team {
                        HeroPill(text: "Each week: \(challenge.weeklyStake)")
                    }
                    if !challenge.finalStake.isEmpty {
                        HeroPill(text: challenge.mode == .team
                                 ? "\(challenge.teamWeeks) team weeks: \(challenge.finalStake)"
                                 : "At the end: \(challenge.finalStake)")
                    }
                }
                if challenge.status(of: me) == .invited {
                    ChallengeAnswerCard(challenge: challenge)
                } else {
                    ChallengeVersusCard(challenge: challenge, me: me)
                    if challenge.state == .on, challenge.status(of: me) == .in, challenge.hasStarted,
                       challenge.covers(challenge.today) {
                        // The one obvious thing to do here: log today, with a photo if I want.
                        ChallengeTodayCard(challenge: challenge, me: me ?? "", problem: problem) {
                            Task { await toggle(challenge, day: challenge.today) }
                        }
                    }
                    if challenge.state == .done {
                        ChallengeEndCard(challenge: challenge, me: me) { rematch = ChallengeDraft(rematch: challenge, me: me, store: store, friends: Friends.shared.friends.map(\.id)) }
                    } else if let latest = challenge.results.filter({ !$0.final }).max(by: { $0.week < $1.week }),
                              latest.week == (challenge.week ?? 0) - 1 {
                        // Monday 9 AM: last week's result stays on top for the week.
                        WeekResultCard(challenge: challenge, result: latest, me: me)
                    }
                    board(challenge)
                    ProofWall(challenge: challenge, me: me)
                    if let problem, !(challenge.hasStarted && challenge.covers(challenge.today)) {
                        Text(problem).font(.footnote).foregroundStyle(Theme.error)
                    }
                    if challenge.state == .on, challenge.status(of: me) == .in, let me,
                       !challenge.checks.contains(where: { $0.who == me }) {
                        // Just said I'm in: what happens now, and where it lives.
                        ChallengeJoinedCard(challenge: challenge, me: me) {
                            dismiss()
                            AppRouter.shared.goTo = AppRouter.GoTo(place: .habits)
                        }
                    }
                    CheckInFeed(challenge: challenge, me: me)
                    results(challenge)
                    actions(challenge)
                }
            }
            .padding(16)
        }
        .sheet(isPresented: $inviting) {
            ChallengeInviteSheet(challenge: challenge)
        }
        .sheet(item: $rematch) { draft in
            NewChallengeView(draft: draft)
                .environment(store)
        }
        .confirmationDialog(challenge.host == me ? "Leaving ends it for everyone" : "Leave this challenge?",
                            isPresented: $confirmLeave, titleVisibility: .visible) {
            if challenge.host == me, challenge.state == .on {
                // B3: hand it to someone still in it, so it goes on without me.
                ForEach(challenge.joined.filter { $0.id != me }) { person in
                    Button("Hand it to \(person.name) and leave") {
                        Task {
                            do {
                                try await challenges.handOver(challenge, to: person.id)
                                dismiss()
                            } catch {
                                problem = error.localizedDescription
                            }
                        }
                    }
                }
            }
            Button(challenge.host == me ? "End it for everyone" : "Leave", role: .destructive) {
                Task {
                    do {
                        try await challenges.leave(challenge)
                        dismiss()
                    } catch {
                        problem = error.localizedDescription
                    }
                }
            }
        } message: {
            Text(challenge.host == me
                 ? (challenge.joined.contains { $0.id != me } && challenge.state == .on
                    ? "Hand it to someone so it keeps going, or end it: its photos are deleted for everyone. Your habit stays."
                    : "It ends for everyone and its photos are deleted. Your habit stays.")
                 : "Your habit stays, and nobody is told.")
        }
    }

    // MARK: - This week

    @ViewBuilder
    private func board(_ challenge: Challenge) -> some View {
        let week = challenge.week ?? (challenge.hasStarted ? max(challenge.weeks - 1, 0) : 0)
        PlanCard(title: challenge.hasStarted ? "Week \(week + 1)" : "Starting soon") {
            if !challenge.hasStarted {
                Text("It starts \(challenge.whenText.replacingOccurrences(of: "Starts ", with: "")). Log the habit like always and it counts.")
                    .font(.subheadline).foregroundStyle(Theme.secondaryText)
            }
            ForEach(challenge.standings(week: week)) { standing in
                ChallengePersonRow(challenge: challenge, standing: standing, week: week, isMe: standing.id == me,
                                   canNudge: challenge.state == .on && challenge.week != nil && standing.id != me
                                       && challenge.nudgesLeft > 0 && !standing.hitGoal && !standing.paused,
                                   onDay: { day in Task { await toggle(challenge, day: day) } },
                                   onNudge: { Task { await nudge(challenge, standing.person) } })
                if standing.id != challenge.standings(week: week).last?.id { Divider() }
            }
            if !challenge.invited.isEmpty {
                Text("Waiting on \(challenge.invited.map(\.name).formatted(.list(type: .and)))")
                    .font(.caption).foregroundStyle(Theme.secondaryText)
            }
            if challenge.mode == .team {
                Text("🙌 Team weeks so far: \(challenge.teamWeeksMade) of \(challenge.teamWeeks)")
                    .font(.subheadline.weight(.semibold))
            }
        }
    }

    /// Tapping one of my days: logs the linked habit (which sends it), or just the challenge.
    private func toggle(_ challenge: Challenge, day: String) async {
        guard let me, day <= challenge.today else { return }
        problem = nil
        let done = challenge.check(me, day: day) == nil
        if let habitId = challenge.person(me)?.habit, let habit = store.habits.first(where: { $0.id == habitId }),
           let date = ChallengeDays.localDate(day, calendar: .current) {
            store.setCheck(habit, on: date, checked: done)
        }
        do {
            try await challenges.log(challenge, day: day, done: done)
            if done { Haptics.success() }
        } catch {
            problem = error.localizedDescription
        }
    }

    private func nudge(_ challenge: Challenge, _ person: Challenge.Person) async {
        do {
            try await challenges.nudge(challenge, person)
            Haptics.success()
        } catch {
            problem = error.localizedDescription
        }
    }

    // MARK: - Weeks so far

    @ViewBuilder
    private func results(_ challenge: Challenge) -> some View {
        let weekly = challenge.results.filter { !$0.final }.sorted { $0.week > $1.week }
        if !weekly.isEmpty {
            PlanCard(title: "Weeks so far") {
                ForEach(weekly, id: \.week) { result in
                    HStack(alignment: .firstTextBaseline) {
                        Text("Week \(result.week + 1)").font(.subheadline.weight(.semibold))
                        Spacer()
                        Text(ChallengeText.result(result, in: challenge, me: me))
                            .font(.subheadline).foregroundStyle(Theme.secondaryText)
                            .multilineTextAlignment(.trailing)
                    }
                    if let me, result.losers.contains(me), !result.settled.contains(me), !challenge.weeklyStake.isEmpty {
                        Button("Already paid up ✓") {
                            Task {
                                do { try await challenges.settle(challenge, week: result.week) } catch { problem = error.localizedDescription }
                            }
                        }
                        .font(.footnote.weight(.semibold))
                    }
                }
            }
        }
    }

    // MARK: - Pause, invite, leave

    @ViewBuilder
    private func actions(_ challenge: Challenge) -> some View {
        if challenge.state == .on {
            VStack(spacing: 10) {
                // One pause per person: this week, unless an earlier week was paused already.
                if let week = challenge.week, let mine = challenge.person(me),
                   mine.pausedWeek.map({ $0 >= week }) ?? true {
                    let pausedNow = mine.pausedWeek == week
                    Button(pausedNow ? "Un-pause this week" : "⏸ Pause this week (once)") {
                        Task {
                            do { try await challenges.pause(challenge, week: week, on: !pausedNow) } catch { problem = error.localizedDescription }
                        }
                    }
                    .buttonStyle(PlainPlanButtonStyle())
                }
                if let habitId = challenge.person(me)?.habit, let habit = store.habits.first(where: { $0.id == habitId }) {
                    PlanCard(title: nil) {
                        Toggle(isOn: Binding(get: { !remindersOff }, set: { on in
                            remindersOff = !on
                            ChallengeNotifications.sync()
                        })) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Remind me on my usual days").font(.body.weight(.semibold))
                                Text(habit.usualDays?.isEmpty == false && habit.usualEnd != nil
                                     ? "Once, at the end of your usual time, only if you haven't logged it."
                                     : "Set usual days and a time on the habit \(habit.emoji) \(habit.name) to get one.")
                                    .font(.footnote).foregroundStyle(Theme.secondaryText)
                            }
                        }
                    }
                }
                if challenge.host == me, challenge.stillOpen, challenge.people.count < 8 {
                    Button("Invite more friends") { inviting = true }
                        .buttonStyle(PlainPlanButtonStyle())
                }
                Button("Leave the challenge") { confirmLeave = true }
                    .font(.footnote)
                    .foregroundStyle(Theme.secondaryText)
                    .padding(.top, 4)
            }
        }
    }
}

/// One person this week: face, name, the 7 days, "2 of 3", and 👋.
private struct ChallengePersonRow: View {
    let challenge: Challenge
    let standing: Challenge.Standing
    let week: Int
    let isMe: Bool
    let canNudge: Bool
    let onDay: (String) -> Void
    let onNudge: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Avatar(name: standing.person.name, id: standing.id, size: 32)
                VStack(alignment: .leading, spacing: 1) {
                    Text(isMe ? "You" : standing.person.name).font(.body.weight(.semibold))
                    Text(line).font(.caption).foregroundStyle(standing.hitGoal ? Theme.success : Theme.secondaryText)
                }
                Spacer()
                let wins = challenge.wins(standing.id)
                if wins > 0, challenge.mode != .team, challenge.mode != .owe {
                    Text("🏆 \(wins)").font(.subheadline.weight(.bold)).accessibilityLabel("\(wins) weeks won")
                }
                if canNudge {
                    Button(action: onNudge) { Text("👋").font(.title3) }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Nudge \(standing.person.name)")
                }
            }
            HStack(spacing: 6) {
                ForEach(challenge.days(ofWeek: week), id: \.self) { day in
                    let done = challenge.check(standing.id, day: day) != nil
                    let future = day > challenge.today
                    Button { onDay(day) } label: {
                        VStack(spacing: 2) {
                            Text(ChallengeDays.letter(day)).font(.caption2.weight(.bold))
                                .foregroundStyle(day == challenge.today ? Theme.primary : Theme.secondaryText)
                            ZStack {
                                Circle().fill(done ? Theme.primary : Theme.surfaceSecondary)
                                if done {
                                    Text(challenge.emoji.isEmpty ? "✓" : challenge.emoji).font(.system(size: 13))
                                } else if isMe, !future, challenge.state == .on {
                                    // Mine can be tapped: say so.
                                    Image(systemName: "plus").font(.system(size: 11, weight: .bold)).foregroundStyle(Theme.primary)
                                }
                            }
                            .frame(width: 30, height: 30)
                            .overlay(Circle().stroke(day == challenge.today ? Theme.primary : .clear, lineWidth: 2))
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.plain)
                    .disabled(!isMe || future || challenge.state != .on)
                    .accessibilityLabel("\(ChallengeDays.date(day)?.formatted(.dateTime.weekday(.wide)) ?? day), \(done ? "done" : "not yet")")
                }
            }
        }
        .padding(.vertical, 2)
    }

    /// "2 of 3 this week", "Goal hit 🎉", "Paused this week".
    private var line: String {
        if standing.paused { return "⏸ Paused this week" }
        if standing.hitGoal { return "\(standing.done) of \(standing.person.goal) · goal hit 🎉" }
        return "\(standing.done) of \(standing.person.goal) this week"
    }
}

/// Right after I'm in (until I log a first day): when it starts, which habit counts, my
/// goal, and where to find it again. Without it, saying yes felt like it went nowhere.
struct ChallengeJoinedCard: View {
    let challenge: Challenge
    let me: String
    var onHabits: () -> Void
    @Environment(ItemStore.self) private var store

    var body: some View {
        PlanCard(title: "✅ You're in") {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(steps, id: \.self) { step in
                    Text(step).font(.subheadline)
                }
            }
            Button("Go to my habits", action: onHabits)
                .buttonStyle(PlainPlanButtonStyle())
        }
    }

    private var steps: [String] {
        let mine = challenge.person(me)
        let habit = mine?.habit.flatMap { id in store.habits.first { $0.id == id } }
        let goal = mine?.goal ?? 3
        let others = challenge.joined.filter { $0.id != me }.map(\.name)
        var out: [String] = []
        if challenge.hasStarted {
            out.append("📅 It's on now: \(challenge.whenText.lowercased()).")
        } else {
            out.append("📅 It starts \(challenge.whenText.replacingOccurrences(of: "Starts ", with: "")).")
        }
        if let habit {
            out.append("\(habit.emoji) Tap \"I did it today\" up top, or log \(habit.name) on Home. Both count.")
        } else {
            out.append("✔️ Tap \"I did it today\" up top when you do it.")
        }
        out.append("🎯 Your goal: \(goal) \(goal == 1 ? "day" : "days") a week.")
        if !others.isEmpty {
            out.append("👀 You'll see \(others.formatted(.list(type: .and))) here as they log theirs.")
        }
        out.append("🏆 It lives in Habits › Your challenges.")
        return out
    }
}

/// "Angel challenged you": my goal, my habit, Join or No thanks.
struct ChallengeAnswerCard: View {
    let challenge: Challenge
    @Environment(ItemStore.self) private var store
    @State private var goal: Int
    @State private var habitId: String?
    @State private var busy = false
    @State private var problem: String?
    @State private var challenges = Challenges.shared

    init(challenge: Challenge) {
        self.challenge = challenge
        _goal = State(initialValue: challenge.person(Challenges.shared.myId)?.goal ?? 3)
    }

    var body: some View {
        PlanCard(title: "🏆 \(challenge.hostName) challenged you") {
            Text(challenge.mode.detail).font(.subheadline).foregroundStyle(Theme.secondaryText)
            Text("IN IT").font(.caption.weight(.bold)).tracking(0.5).foregroundStyle(Theme.secondaryText)
            FaceStack(people: (challenge.joined + challenge.invited).map { (id: $0.id, name: $0.name) }, size: 28, limit: 8)
            Stepper(value: $goal, in: 1...7) {
                Text("My goal: \(goal) \(goal == 1 ? "day" : "days") a week").font(.body.weight(.semibold))
            }
            Text("WHICH OF MY HABITS COUNTS").font(.caption.weight(.bold)).tracking(0.5).foregroundStyle(Theme.secondaryText)
            FlowLayout(spacing: 6) {
                ForEach(store.habits) { habit in
                    PlanChip(text: "\(habit.emoji) \(habit.name)", selected: habitId == habit.id) { habitId = habit.id }
                }
                PlanChip(text: "\(challenge.emoji) New: \(challenge.title)", selected: habitId == nil) { habitId = nil }
            }
            if let problem { Text(problem).font(.footnote).foregroundStyle(Theme.error) }
            Button {
                Task { await answer(join: true) }
            } label: {
                if busy { ProgressView().tint(.white) } else { Text("I'm in 💪") }
            }
            .buttonStyle(FunButtonStyle())
            .disabled(busy)
            Button("No thanks") { Task { await answer(join: false) } }
                .buttonStyle(PlainPlanButtonStyle())
                .disabled(busy)
            Text("Joining is free. Saying no is quiet: \(challenge.hostName) just won't see you in it.")
                .font(.caption).foregroundStyle(Theme.secondaryText)
        }
        .onAppear {
            // The habit with the same name, if I have one.
            if habitId == nil {
                habitId = store.habits.first { $0.name.localizedCaseInsensitiveCompare(challenge.title) == .orderedSame }?.id
            }
        }
    }

    private func answer(join: Bool) async {
        busy = true
        problem = nil
        defer { busy = false }
        var habit = habitId.flatMap { id in store.habits.first { $0.id == id } }
        var made: Habit?
        if join, habit == nil {
            made = store.addHabit(name: challenge.title, emoji: challenge.emoji, perWeek: goal)
            habit = made
        }
        do {
            try await challenges.answer(challenge, join: join, goal: goal, habit: habit)
            if join { Haptics.success() }
        } catch {
            if let made { store.deleteHabit(made) }
            problem = error.localizedDescription
        }
    }
}

/// The host invites more friends, until week 1 ends.
private struct ChallengeInviteSheet: View {
    let challenge: Challenge
    @Environment(\.dismiss) private var dismiss
    @State private var friends = Friends.shared
    @State private var picked: Set<String> = []
    @State private var problem: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    let left = friends.friends.filter { friend in !challenge.people.contains { $0.id == friend.id } }
                    if left.isEmpty {
                        Text("Everyone's already in it or invited.").foregroundStyle(Theme.secondaryText)
                    } else {
                        FlowLayout(spacing: 4) {
                            ForEach(left) { friend in
                                FriendToggle(friend: friend, on: picked.contains(friend.id)) {
                                    if picked.contains(friend.id) {
                                        picked.remove(friend.id)
                                    } else if challenge.people.count + picked.count < 8 {
                                        picked.insert(friend.id)
                                    }
                                }
                            }
                        }
                    }
                    if let problem { Text(problem).font(.footnote).foregroundStyle(Theme.error) }
                }
                .padding(16)
            }
            .background(Theme.background)
            .navigationTitle("Invite more")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Send") {
                        Task {
                            do {
                                try await Challenges.shared.invite(challenge, friends: Array(picked))
                                dismiss()
                            } catch {
                                problem = error.localizedDescription
                            }
                        }
                    }
                    .disabled(picked.isEmpty)
                }
            }
        }
        .tint(Theme.primary)
    }
}

/// Words for results, kind to everyone.
enum ChallengeText {
    /// "You" or their first name.
    static func who(_ id: String, in challenge: Challenge, me: String?) -> String {
        id == me ? "You" : (challenge.person(id)?.name ?? "Someone")
    }

    static func names(_ ids: [String], in challenge: Challenge, me: String?) -> String {
        ids.map { $0 == me ? "You" : (challenge.person($0)?.name ?? "Someone") }.formatted(.list(type: .and))
    }

    /// "Gym with Angel", "Gym with Angel and Maya", "Gym with 3 friends".
    static func withWhom(_ challenge: Challenge, me: String?) -> String {
        let others = challenge.joined.filter { $0.id != me }.map(\.name)
        switch others.count {
        case 0: return challenge.title
        case 1, 2: return "\(challenge.title) with \(others.formatted(.list(type: .and)))"
        default: return "\(challenge.title) with \(others.count) friends"
        }
    }

    /// Home's small line: "Week 1 of 6 · You 1/3 · Angel 0/2", or "Starts Mon, Jan 4".
    static func homeLine(_ challenge: Challenge, me: String?) -> String {
        guard let week = challenge.week else { return challenge.whenText }
        let people = challenge.joined.sorted { a, b in a.id == me && b.id != me }
        let scores = people.prefix(3).map { person in
            "\(person.id == me ? "You" : person.name) \(challenge.checkedDays(person.id, week: week).count)/\(person.goal)"
        }
        return ([challenge.whenText] + scores).joined(separator: " · ")
    }

    /// "Today", "Yesterday", "Mon".
    static func day(_ day: String, today: String) -> String {
        if day == today { return "Today" }
        if day == ChallengeDays.add(today, -1) { return "Yesterday" }
        return ChallengeDays.date(day)?.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()) ?? day
    }

    /// Monday's big line: "Angel took week 1", "You took week 1 🏆", "The team made week 1 🙌".
    static func headline(_ result: Challenge.Result, in challenge: Challenge, me: String?) -> String {
        let week = result.week + 1
        let paused = challenge.person(me)?.pausedWeek == result.week
        if paused { return "Week \(week) is done" }
        if challenge.mode == .team { return result.team ? "The team made week \(week) 🙌" : "Week \(week) is done" }
        let iLost = me.map { result.losers.contains($0) } ?? false
        if result.losers.isEmpty { return "Everyone won week \(week) 🎉" }
        if challenge.mode == .owe { return iLost ? "Week \(week) is done" : "You hit your goal ✓" }
        if iLost {
            let by = result.winners.filter { $0 != me }
            return by.isEmpty ? "Week \(week) is done" : "\(names(by, in: challenge, me: me)) took week \(week)"
        }
        return "You took week \(week) 🏆"
    }

    /// Always something kind about my week.
    static func kindLine(_ result: Challenge.Result, in challenge: Challenge, me: String?) -> String {
        guard let me else { return "" }
        if challenge.person(me)?.pausedWeek == result.week { return "You paused that one. New week's on." }
        let done = challenge.checkedDays(me, week: result.week).count
        let went = done == 0 ? "New week, fresh start." : "You went \(done) \(done == 1 ? "time" : "times")."
        if challenge.mode == .team { return result.team ? "\(went) Everyone hit their goal." : "\(went) New week's on, together." }
        if result.losers.isEmpty { return "\(went) Nobody owes anything." }
        return result.losers.contains(me) ? "\(went) New week's on." : "\(went) Nice."
    }

    /// "You won Gym 🏆", "Angel won Gym", "It's a tie 🤝", "You did it together 🎉".
    static func finalHeadline(_ result: Challenge.Result, in challenge: Challenge, me: String?) -> String {
        if challenge.mode == .team { return result.team ? "You did it together 🎉" : "Look how far you all came" }
        if result.losers.isEmpty { return "It's a tie 🤝" }
        if let me, result.winners.contains(me) { return "You won \(challenge.title) 🏆" }
        return "\(names(result.winners, in: challenge, me: me)) won \(challenge.title)"
    }

    static func finalStakeLine(_ result: Challenge.Result, in challenge: Challenge, me: String?) -> String {
        if challenge.mode == .team { return result.team ? "\(challenge.finalStake), earned." : "Rematch?" }
        if result.losers.isEmpty { return "Nobody owes the big one." }
        if let me, result.losers.contains(me) { return "\(challenge.finalStake), that's on you." }
        return "\(names(result.losers, in: challenge, me: me)) \(result.losers.count == 1 ? "owes" : "owe") you: \(challenge.finalStake.lowercased())."
    }

    /// Photos can be kept until 14 days after the end.
    static func canStillKeep(_ challenge: Challenge, now: Date = Date()) -> Bool {
        guard challenge.state == .done, let ended = challenge.endedAt.flatMap(SyncWire.date(from:)) else { return false }
        return now.timeIntervalSince(ended) < 14 * 86_400
    }

    /// "Angel took it", "Everyone hit their goal 🎉", "Team made it 🙌".
    static func result(_ result: Challenge.Result, in challenge: Challenge, me: String?) -> String {
        switch challenge.mode {
        case .team:
            return result.team ? "Team made it 🙌" : "Close one, next week 💪"
        case .owe:
            if result.losers.isEmpty { return "Everyone hit it 🎉" }
            if let me, result.losers == [me] { return "You owe this one" }
            return "\(names(result.losers, in: challenge, me: me)) \(result.losers.count == 1 ? "owes" : "owe")"
        case .goal, .most:
            if result.winners.isEmpty { return "Nobody this time" }
            if result.losers.isEmpty { return "Tie, everyone won 🎉" }
            return "\(names(result.winners, in: challenge, me: me)) took it 🏆"
        }
    }
}

/// Today, at the top of the challenge: one big "I did it today", then proof. Once logged:
/// done, the photo (or a way to add one), and undo. Also which habit counts.
struct ChallengeTodayCard: View {
    let challenge: Challenge
    let me: String
    let problem: String?
    let onToggle: () -> Void
    @Environment(ItemStore.self) private var store
    @State private var challenges = Challenges.shared
    @State private var confirmUndo = false

    var body: some View {
        let check = challenge.check(me, day: challenge.today)
        let week = challenge.week ?? 0
        let done = challenge.checkedDays(me, week: week).count
        let goal = challenge.person(me)?.goal ?? 3
        let habit = challenge.person(me)?.habit.flatMap { id in store.habits.first { $0.id == id } }
        PlanCard(title: nil) {
            Text("TODAY · \(done) OF \(goal) THIS WEEK").font(.caption.weight(.bold)).tracking(0.5).foregroundStyle(Theme.secondaryText)
            if let check {
                HStack(spacing: 8) {
                    Text("✅").font(.title2)
                    Text("\(challenge.title) done today").font(.system(size: 20, weight: .heavy))
                    Spacer()
                    Button("Undo") {
                        if check.photoId != nil { confirmUndo = true } else { onToggle() }
                    }
                    .font(.footnote).foregroundStyle(Theme.secondaryText)
                    .confirmationDialog("Undo today?", isPresented: $confirmUndo, titleVisibility: .visible) {
                        Button("Undo today", role: .destructive, action: onToggle)
                    } message: {
                        Text("Your photo is saved. It comes back if you log today again.")
                    }
                }
                if check.photoId != nil {
                    // The whole picture in an instant-photo frame, like the mockup.
                    ProofCard(challenge: challenge, check: check, me: me, fit: true, height: 220, tilt: -1,
                              sticker: ("\(done) of \(goal)", done >= goal ? "done for the week" : "this week"))
                        .padding(.vertical, 6)
                        .frame(maxWidth: .infinity)
                } else if challenge.photos {
                    Text("Add a photo so the others can see. Optional.").font(.footnote).foregroundStyle(Theme.secondaryText)
                    ProofButtons(challenge: challenge, day: challenge.today)
                }
                ChallengeTagRow(challenge: challenge, check: check, me: me)
            } else if challenge.photos {
                // One way in (mockup 3): the photo logs the day too; no photo is one tap under it.
                ProofButtons(challenge: challenge, day: challenge.today, onJustLog: onToggle)
            } else {
                Button(action: onToggle) {
                    Text("💪 I did \(challenge.title.lowercased()) today")
                }
                .buttonStyle(FunButtonStyle())
            }
            if let problem { Text(problem).font(.footnote).foregroundStyle(Theme.error) }
            habitLine(habit)
        }
    }

    /// "Logging 🏋️ Gym on Home counts too", with a way to switch habits during week 1.
    @ViewBuilder
    private func habitLine(_ habit: Habit?) -> some View {
        let text = habit.map { "Logging \($0.emoji) \($0.name) on Home counts too." } ?? "Pick which of your habits counts."
        if challenge.stillOpen, !store.habits.isEmpty {
            Menu {
                ForEach(store.habits) { option in
                    Button {
                        Task { try? await challenges.setGoal(challenge, goal: challenge.person(me)?.goal ?? 3, habit: option) }
                    } label: {
                        if option.id == habit?.id { Label("\(option.emoji) \(option.name)", systemImage: "checkmark") }
                        else { Text("\(option.emoji) \(option.name)") }
                    }
                }
            } label: {
                HStack(spacing: 4) {
                    Text(text).font(.footnote).foregroundStyle(Theme.secondaryText)
                    Text("Change").font(.footnote.weight(.semibold))
                }
            }
        } else {
            Text(text).font(.footnote).foregroundStyle(Theme.secondaryText)
        }
    }
}
