import SwiftUI

/// Home's habits row, for logging only (adding and editing live in the Habits tab).
/// Tap a habit when I did it today, tap again to undo. Right after a tap, one kind
/// line says how the week is going. Hidden while I have no habits.
struct HabitsSection: View {
    let now: Date

    @Environment(ItemStore.self) private var store
    @State private var opened: Habit?
    /// The habit I just checked, so the line under the row can talk about it.
    @State private var lastLogged: String?
    /// Reached ⭐ for the first time.
    @State private var celebrating: Habit?
    @State private var challenges = Challenges.shared
    @State private var openedChallenge: OpenChallenge?
    /// 📸 Proof for today, right after logging a challenge habit.
    @State private var proofFor: ProofTarget?

    var body: some View {
        Section {
            VStack(alignment: .leading, spacing: 10) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(store.habits.prefix(ItemStore.habitLimit)) { habit in
                            chip(habit)
                        }
                    }
                    .padding(.vertical, 2)
                }
                footer
                proofLine
                challengeRows
                challengeNews
            }
            .padding(.vertical, 4)
            .listRowBackground(Theme.surface)
            .sheet(item: $opened) { habit in
                HabitSheet(habitId: habit.id)
                    .environment(store)
                    .presentationDragIndicator(.visible)
            }
            .sheet(item: $openedChallenge) { opened in
                ChallengeView(id: opened.id)
                    .environment(store)
            }
            .sheet(item: $proofFor) { target in
                ProofSheet(challengeId: target.challengeId, day: target.day) {
                    proofFor = nil
                    // Opens once this sheet is gone (two at once never shows).
                    Task { try? await Task.sleep(for: .milliseconds(700)); openedChallenge = OpenChallenge(id: target.challengeId) }
                }
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
            }
        } header: {
            SectionTitle("Habits")
        }
    }

    private func chip(_ habit: Habit) -> some View {
        let progress = store.progress(habit, now: now)
        let done = progress.doneToday
        return Button { toggle(habit) } label: {
            HStack(spacing: 8) {
                Text(habit.emoji)
                    .font(.title3)
                VStack(alignment: .leading, spacing: 4) {
                    Text(habit.name)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                    WeekDots(done: progress.thisWeek, target: progress.target, onFilled: done)
                    if let versus = versus(habit) {
                        Text(versus).font(.caption2.weight(.semibold)).lineLimit(1)
                    }
                }
                if done {
                    Image(systemName: "checkmark")
                        .font(.caption.weight(.bold))
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            // Done today is the full signature color, so it can't be mistaken for not yet
            // (the soft one was too close to it in most themes, dark ones above all).
            .background(done ? Theme.primary : Theme.surfaceSecondary,
                        in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(chipEdge(habit, done: done), lineWidth: inChallenge(habit) ? 2 : 1))
            .foregroundStyle(done ? Theme.onPrimary : Theme.text)
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button { opened = habit } label: {
                Label("How it's going", systemImage: "chart.line.uptrend.xyaxis")
            }
        }
        .accessibilityLabel("\(habit.name), \(progress.thisWeek) of \(progress.target) this week" + (versus(habit).map { ", challenge: \($0)" } ?? ""))
        .accessibilityValue(done ? "Done today" : "Not yet today")
        .accessibilityHint("Double tap to log today, or undo it.")
    }

    @ViewBuilder
    private var footer: some View {
        if let celebrating {
            Button { opened = celebrating; self.celebrating = nil } label: {
                footerLine("⭐ \(celebrating.name) is a habit now. You did that.")
            }
            .buttonStyle(.plain)
        } else if let id = lastLogged, let habit = store.habits.first(where: { $0.id == id }) {
            let progress = store.progress(habit, now: now)
            Button { opened = habit } label: {
                footerLine("\(habit.emoji) \(progress.thisWeek) of \(progress.target) this week. \(progress.message)"
                           + (inChallenge(habit) ? " Counts for your challenge 🏆" : ""))
            }
            .buttonStyle(.plain)
        } else {
            Text("Tap one when you do it today. Hold it for more.")
                .font(.footnote)
                .foregroundStyle(Theme.secondaryText)
        }
    }

    private func footerLine(_ text: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(text)
                .font(.footnote)
                .foregroundStyle(Theme.text)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(Theme.secondaryText)
        }
        .contentShape(Rectangle())
    }

    /// A challenge's habit keeps its ring when done too (light on the filled chip).
    private func chipEdge(_ habit: Habit, done: Bool) -> Color {
        if inChallenge(habit) { return done ? Theme.onPrimary.opacity(0.6) : Theme.primary }
        return done ? .clear : Theme.outline
    }

    // MARK: - Challenges

    private func inChallenge(_ habit: Habit) -> Bool {
        challenges.isShown && !challenges.linked(to: habit).isEmpty
    }

    /// "🏆 A 2": how the others are doing this week, on the habit's chip.
    private func versus(_ habit: Habit) -> String? {
        guard challenges.isShown, let challenge = challenges.linked(to: habit).first, let week = challenge.week else { return nil }
        let others = challenge.joined.filter { $0.id != challenges.myId }
        guard !others.isEmpty else { return nil }
        let parts = others.prefix(2).map { "\($0.name.prefix(1)) \(challenge.checkedDays($0.id, week: week).count)" }
        return "🏆 " + parts.joined(separator: " · ") + (others.count > 2 ? " +\(others.count - 2)" : "")
    }

    /// Right after logging a challenge habit: "📸 Add proof for Gym with Angel".
    @ViewBuilder
    private var proofLine: some View {
        let today = Habits.dayKey(now, calendar: .current)
        if let id = lastLogged, let habit = store.habits.first(where: { $0.id == id }),
           let challenge = challenges.proofWanted(for: habit, day: today) {
            Button { proofFor = ProofTarget(challengeId: challenge.id, day: today) } label: {
                HStack(spacing: 8) {
                    Text("📸").font(.title3)
                    Text("Add proof for \(ChallengeText.withWhom(challenge, me: challenges.myId))")
                        .font(.footnote.weight(.semibold))
                    Spacer(minLength: 4)
                    Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(Theme.secondaryText)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(Theme.primarySoft, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .foregroundStyle(Theme.onPrimarySoft)
            }
            .buttonStyle(.plain)
        }
    }

    /// Each running challenge, one small line: "🏋️ Gym with Angel · Week 1 of 6 · You 1/3 · Angel 0/3".
    @ViewBuilder
    private var challengeRows: some View {
        if challenges.isShown {
            ForEach(challenges.running.prefix(3)) { challenge in
                Button { openedChallenge = OpenChallenge(id: challenge.id) } label: {
                    HStack(spacing: 8) {
                        Text(challenge.emoji.isEmpty ? "🏆" : challenge.emoji)
                        VStack(alignment: .leading, spacing: 1) {
                            Text("🏆 \(ChallengeText.withWhom(challenge, me: challenges.myId))")
                                .font(.footnote.weight(.semibold))
                                .lineLimit(1)
                            Text(ChallengeText.homeLine(challenge, me: challenges.myId))
                                .font(.caption)
                                .foregroundStyle(Theme.secondaryText)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 4)
                        Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(Theme.secondaryText)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(Theme.surfaceSecondary, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.outline))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Challenge: \(ChallengeText.withWhom(challenge, me: challenges.myId)), \(ChallengeText.homeLine(challenge, me: challenges.myId))")
            }
        }
    }

    /// Something happened: an invite, or Monday's result. Otherwise nothing.
    @ViewBuilder
    private var challengeNews: some View {
        if challenges.isShown {
            if let invite = challenges.invites.first {
                Button { openedChallenge = OpenChallenge(id: invite.id) } label: {
                    footerLine("🏆 \(invite.hostName) challenged you: \(invite.title), \(invite.weeks) weeks. Tap to answer.")
                }
                .buttonStyle(.plain)
            } else if let fresh = freshResult {
                Button { openedChallenge = OpenChallenge(id: fresh.0.id) } label: {
                    footerLine("\(fresh.0.emoji) \(ChallengeText.headline(fresh.1, in: fresh.0, me: challenges.myId))")
                }
                .buttonStyle(.plain)
            }
        }
    }

    /// Last week's result, shown on Monday (the day it comes).
    private var freshResult: (Challenge, Challenge.Result)? {
        for challenge in challenges.running {
            guard let week = challenge.week, week > 0, ChallengeDays.letter(challenge.today) == "M",
                  let result = challenge.results.first(where: { $0.week == week - 1 && !$0.final }) else { continue }
            return (challenge, result)
        }
        return nil
    }

    private func toggle(_ habit: Habit) {
        let checked = store.toggleCheck(habit, on: Date())
        if checked { Haptics.success() } else { Haptics.light() }
        withAnimation {
            lastLogged = checked ? habit.id : nil
            if checked, store.celebrates(habit, store.progress(habit)) { celebrating = habit }
        }
    }
}

/// ●●○: days done this week against the goal, and "+1" past it. A day still to go is
/// an empty ring, so it reads as different from a done day by shape, not only color.
struct WeekDots: View {
    let done: Int
    let target: Int
    var size: CGFloat = 6
    /// On a chip filled with the signature color (done today on Home).
    var onFilled = false

    var body: some View {
        let fill = onFilled ? Theme.onPrimary : Theme.primary
        HStack(spacing: 3) {
            ForEach(0..<max(target, 1), id: \.self) { index in
                if index < done {
                    Circle()
                        .fill(fill)
                        .frame(width: size, height: size)
                } else {
                    Circle()
                        .strokeBorder(onFilled ? Theme.onPrimary.opacity(0.7) : Theme.secondaryText, lineWidth: 1)
                        .frame(width: size, height: size)
                }
            }
            if done > target {
                Text("+\(done - target)")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(fill)
            }
        }
        .accessibilityHidden(true)
    }
}

/// Which challenge and day the proof sheet is for.
struct ProofTarget: Identifiable, Hashable {
    let challengeId: String
    let day: String
    var id: String { "\(challengeId)|\(day)" }
}
