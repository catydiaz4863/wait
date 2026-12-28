import SwiftUI

/// The Habits tab: my wins so far, every habit and how it's going, and adding,
/// editing or deleting them. Logging day to day happens on Home. Challenges sit
/// around the habits, not on top of them (see `ChallengesSection`).
struct HabitsView: View {
    let now: Date

    @Environment(ItemStore.self) private var store
    @State private var editing: HabitEditorView.Target?
    @State private var makingChallenge = false
    @State private var openedChallenge: OpenChallenge?
    @AppStorage(FreshStart.key) private var freshStart = false
    @AppStorage(FirstVisitHint.Place.habits.key) private var hintSeen = false

    /// One tap to start the usual ones; everything can be changed after.
    struct Starter: Identifiable {
        let name: String
        let emoji: String
        let perWeek: Int
        var id: String { name }
    }

    private struct Entry: Identifiable {
        let habit: Habit
        let progress: Habits.Progress
        var id: String { habit.id }
    }

    static let starters = [
        Starter(name: "Gym", emoji: "🏋️", perWeek: 3),
        Starter(name: "Water the plants", emoji: "🪴", perWeek: 7),
        Starter(name: "Read", emoji: "📖", perWeek: 3),
        Starter(name: "Go for a walk", emoji: "🚶", perWeek: 5),
        Starter(name: "Stretch", emoji: "🧘", perWeek: 3),
        Starter(name: "Take my meds", emoji: "💊", perWeek: 7),
    ]

    var body: some View {
        let progresses = store.habits.map { Entry(habit: $0, progress: store.progress($0, now: now)) }
        let starters = Self.starters.filter { starter in
            !store.habits.contains { $0.name.localizedCaseInsensitiveCompare(starter.name) == .orderedSame }
        }

        NavigationStack {
            List {
                // New since the new setup: once, the one thing worth knowing here.
                if freshStart && !hintSeen {
                    Section { FirstVisitHint(.habits, mentionsChallenges: Challenges.shared.isShown) }
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 16))
                }

                ChallengesSection(part: .invites, making: $makingChallenge, opened: $openedChallenge)

                if progresses.isEmpty {
                    Section {
                        Text("Things you want to do regularly, like the gym 3 times a week or watering the plants every day. Any days count, and missing one never resets anything: it just grows a bit slower. Log them from Home with one tap.")
                            .font(.subheadline)
                            .foregroundStyle(Theme.secondaryText)
                            .listRowBackground(Theme.surface)
                    }
                } else {
                    winsSection(Habits.summary(progresses.map { $0.progress }))

                    Section {
                        ForEach(progresses) { entry in
                            NavigationLink(value: entry.habit.id) {
                                HabitRow(habit: entry.habit, progress: entry.progress)
                            }
                            .listRowBackground(Theme.surface)
                        }
                        .onMove { from, to in
                            store.moveHabits(fromOffsets: from, toOffset: to)
                            Haptics.tap()
                        }
                    } header: {
                        SectionTitle("Your habits")
                    } footer: {
                        if progresses.count > 1 {
                            Text(progresses.count > ItemStore.habitLimit
                                 ? "Hold and drag to reorder. Home shows the first \(ItemStore.habitLimit)."
                                 : "Hold and drag to reorder. Home shows them in this order.")
                        }
                    }
                }

                ChallengesSection(part: .running, making: $makingChallenge, opened: $openedChallenge)

                Section {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 10)], spacing: 10) {
                        ForEach(starters) { starter in
                            TemplateTile(title: starter.name, icon: "leaf", emoji: starter.emoji) {
                                store.addHabit(name: starter.name, emoji: starter.emoji, perWeek: starter.perWeek)
                                Haptics.success()
                            }
                        }
                        TemplateTile(title: "Custom", icon: "plus") { editing = .new }
                    }
                    .padding(.vertical, 4)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
                } header: {
                    SectionTitle("Start a habit")
                } footer: {
                    Text("Tap one to add it. You can change the name or how often anytime.")
                }

                ChallengesSection(part: .start, making: $makingChallenge, opened: $openedChallenge)
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .foregroundStyle(Theme.text)
            .navigationTitle("Habits")
            .navigationDestination(for: String.self) { id in
                HabitDetailView(habitId: id)
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { editing = .new } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel("New habit")
                }
            }
            .sheet(item: $editing) { target in
                HabitEditorView(target: target)
                    .environment(store)
            }
            .sheet(isPresented: $makingChallenge) {
                NewChallengeView { made in
                    // Opens once this sheet is gone (two at once never shows).
                    Task { try? await Task.sleep(for: .milliseconds(700)); openedChallenge = OpenChallenge(id: made.id) }
                }
                .environment(store)
            }
            .sheet(item: $openedChallenge) { opened in
                ChallengeView(id: opened.id)
                    .environment(store)
            }
        }
        .tint(Theme.primary)
        // A tip's "Try it" for challenges: Challenge a friend opens here.
        .onChange(of: AppRouter.shared.goTo, initial: true) { _, goTo in
            guard let goTo, goTo.place == .newChallenge || goTo.place == .habits else { return }
            AppRouter.shared.goTo = nil
            if goTo.place == .newChallenge, Challenges.shared.isShown {
                Task { try? await Task.sleep(for: .milliseconds(350)); makingChallenge = true }
            }
        }
    }

    // MARK: - Wins

    private func winsSection(_ summary: Habits.Summary) -> some View {
        Section {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    WinTile(number: "\(summary.thisWeek)", label: "this week")
                    WinTile(number: "\(summary.onTrack) of \(summary.habits)", label: "goals met")
                    WinTile(number: "\(summary.allTime)", label: "all time")
                }
                if let line = Self.stagesLine(summary) {
                    Text(line)
                        .font(.subheadline)
                        .foregroundStyle(Theme.text)
                }
            }
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
        } header: {
            SectionTitle("Your wins")
        }
    }

    /// "⭐ 1 made into a habit · 🌳 2 part of your routine"
    static func stagesLine(_ summary: Habits.Summary) -> String? {
        var parts: [String] = []
        if summary.madeHabits > 0 { parts.append("⭐ \(summary.madeHabits) made into a habit") }
        if summary.routines > 0 { parts.append("🌳 \(summary.routines) part of your routine") }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

/// A number and what it counts, in the wins row.
private struct WinTile: View {
    let number: String
    let label: String

    var body: some View {
        VStack(spacing: 2) {
            Text(number)
                .font(.title2.weight(.bold))
                .foregroundStyle(Theme.onPrimarySoft)
                .minimumScaleFactor(0.6)
                .lineLimit(1)
            Text(label)
                .font(.caption)
                .foregroundStyle(Theme.onPrimarySoft)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .background(Theme.primarySoft, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.outline))
        .accessibilityElement(children: .combine)
    }
}

/// 🏋️ Gym · 3× a week · ●●○ · 🌳 Part of your routine · its notes
private struct HabitRow: View {
    let habit: Habit
    let progress: Habits.Progress

    var body: some View {
        HStack(spacing: 12) {
            Text(habit.emoji)
                .font(.title2)
            VStack(alignment: .leading, spacing: 4) {
                Text(habit.name)
                    .font(.body.weight(.semibold))
                HStack(spacing: 6) {
                    WeekDots(done: progress.thisWeek, target: progress.target)
                    Text("\(progress.thisWeek) of \(progress.target) this week")
                        .font(.caption)
                        .foregroundStyle(Theme.secondaryText)
                }
                Text("\(progress.stage.emoji) \(progress.stage.title)")
                    .font(.caption)
                    .foregroundStyle(Theme.secondaryText)
                if let lines = HabitDetailView.noteLines(habit) {
                    Label(lines.joined(separator: " · "), systemImage: "note.text")
                        .font(.caption)
                        .foregroundStyle(Theme.secondaryText)
                        .lineLimit(1)
                }
            }
        }
        .padding(.vertical, 2)
    }
}
