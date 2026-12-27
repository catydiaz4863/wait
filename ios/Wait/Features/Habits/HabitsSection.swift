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
                    WeekDots(done: progress.thisWeek, target: progress.target)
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
            .background(done ? Theme.primarySoft : Theme.surfaceSecondary,
                        in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(done || inChallenge(habit) ? Theme.primary : Theme.outline,
                              lineWidth: inChallenge(habit) ? 2 : (done ? 1.5 : 1)))
            .foregroundStyle(done ? Theme.onPrimarySoft : Theme.text)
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

/// ●●○: days done this week against the goal, and "+1" past it.
struct WeekDots: View {
    let done: Int
    let target: Int
    var size: CGFloat = 6

    var body: some View {
        HStack(spacing: 3) {
            ForEach(0..<max(target, 1), id: \.self) { index in
                Circle()
                    .fill(index < done ? Theme.primary : Theme.border)
                    .frame(width: size, height: size)
            }
            if done > target {
                Text("+\(done - target)")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(Theme.primary)
            }
        }
        .accessibilityHidden(true)
    }
}
