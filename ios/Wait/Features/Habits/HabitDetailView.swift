import SwiftUI

/// A habit's own sheet, opened from Home.
struct HabitSheet: View {
    let habitId: String

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            HabitDetailView(habitId: habitId, allowsEditing: false)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { dismiss() }
                    }
                }
        }
        .tint(Theme.primary)
    }
}

/// One habit: my notes (a routine's steps), this week (tap a day to log or undo it), how it's going, all time,
/// and logging a day further back. Pushed in the Habits tab, or in HabitSheet.
struct HabitDetailView: View {
    let habitId: String
    /// Editing lives in the Habits tab; Home's sheet only logs and shows progress.
    var allowsEditing = true

    @Environment(ItemStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var editing: HabitEditorView.Target?
    @State private var otherDay = Date()

    var body: some View {
        Group {
            if let habit = store.habits.first(where: { $0.id == habitId }) {
                content(habit, store.progress(habit))
            } else {
                // Deleted from the editor.
                Color.clear.onAppear { dismiss() }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                if allowsEditing, let habit = store.habits.first(where: { $0.id == habitId }) {
                    Button("Edit") { editing = .edit(habit) }
                }
            }
        }
        .sheet(item: $editing) { target in
            HabitEditorView(target: target)
                .environment(store)
        }
    }

    private func content(_ habit: Habit, _ progress: Habits.Progress) -> some View {
        List {
            Section {
                VStack(spacing: 6) {
                    Text(habit.emoji)
                        .font(.system(size: 52))
                    Text(habit.name)
                        .font(.title2.weight(.bold))
                        .multilineTextAlignment(.center)
                    Text("\(habit.rhythm), any days")
                        .font(.subheadline)
                        .foregroundStyle(Theme.secondaryText)
                    let usual = Habits.usualSummary(habit)
                    if !usual.isEmpty {
                        Label("Usually \(usual)", systemImage: habit.onCalendar == true ? "calendar" : "clock")
                            .font(.footnote)
                            .foregroundStyle(Theme.secondaryText)
                            .multilineTextAlignment(.center)
                    }
                }
                .frame(maxWidth: .infinity)
                .listRowBackground(Color.clear)
            }

            if let lines = Self.noteLines(habit) {
                Section {
                    if lines.count == 1 {
                        Text(lines[0])
                            .listRowBackground(Theme.surface)
                    } else {
                        ForEach(Array(lines.enumerated()), id: \.offset) { index, line in
                            HStack(alignment: .firstTextBaseline, spacing: 10) {
                                Text("\(index + 1).")
                                    .font(.subheadline.weight(.semibold).monospacedDigit())
                                    .foregroundStyle(Theme.primary)
                                Text(line)
                            }
                            .listRowBackground(Theme.surface)
                        }
                    }
                } header: {
                    SectionTitle("Notes")
                } footer: {
                    if allowsEditing {
                        Text("Change them with Edit.")
                    }
                }
            }

            Section {
                weekRow(habit)
                Text("\(progress.thisWeek) of \(progress.target) · \(progress.message)")
                    .font(.subheadline)
                    .listRowBackground(Theme.surface)
            } header: {
                SectionTitle("This week")
            } footer: {
                Text("Tap a day to log it, or tap again to undo.")
            }

            Section {
                HStack(spacing: 12) {
                    Text(progress.stage.emoji)
                        .font(.largeTitle)
                    VStack(alignment: .leading, spacing: 6) {
                        Text(progress.stage.title)
                            .font(.headline)
                        ProgressView(value: progress.strength)
                            .tint(Theme.primary)
                            .accessibilityLabel("Habit strength")
                    }
                }
                .padding(.vertical, 4)
                .listRowBackground(Theme.surface)
                if let onTrack = progress.onTrackText {
                    Label(onTrack, systemImage: "calendar")
                        .listRowBackground(Theme.surface)
                }
                Label("\(progress.allTime) \(progress.allTime == 1 ? "time" : "times") all time",
                      systemImage: "sparkles")
                    .listRowBackground(Theme.surface)
            } header: {
                SectionTitle("How it's going")
            } footer: {
                Text("🌱 → 🌿 → 🪴 → 🌳 → ⭐. It grows with every good week, and a slow week only dips it a little. "
                     + "Nothing ever starts over.")
            }

            Section {
                DatePicker("Day", selection: $otherDay, in: ...Date(), displayedComponents: .date)
                    .listRowBackground(Theme.surface)
                let done = store.checkedDays(habit).contains(Habits.dayKey(otherDay, calendar: .current))
                Button(done ? "Undo that day" : "I did it that day") {
                    let checked = store.toggleCheck(habit, on: otherDay)
                    if checked { Haptics.success() } else { Haptics.light() }
                }
                .listRowBackground(Theme.surface)
            } header: {
                SectionTitle("Log another day")
            }

            Section {
                LinkedCard(end: .habit(habit.id))
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
            }
        }
        .foregroundStyle(Theme.text)
    }

    /// The notes, a line each (blank lines and "- " / "• " bullets dropped). Nil if none.
    static func noteLines(_ habit: Habit) -> [String]? {
        guard let text = habit.noteText else { return nil }
        let lines = text.split(whereSeparator: \.isNewline).map { line in
            var line = line.trimmingCharacters(in: .whitespaces)
            for bullet in ["- ", "• ", "* ", "– "] where line.hasPrefix(bullet) {
                line = String(line.dropFirst(bullet.count)).trimmingCharacters(in: .whitespaces)
            }
            return line
        }.filter { !$0.isEmpty }
        return lines.isEmpty ? nil : lines
    }

    /// Sun–Sat of this week; future days can't be logged yet.
    private func weekRow(_ habit: Habit) -> some View {
        let calendar = Calendar.current
        let now = Date()
        let today = calendar.startOfDay(for: now)
        let start = Habits.weekStart(now, calendar: calendar)
        let days = (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: start) }
        let checked = store.checkedDays(habit)
        return HStack(spacing: 4) {
            ForEach(days, id: \.self) { day in
                let isDone = checked.contains(Habits.dayKey(day, calendar: calendar))
                let isToday = calendar.isDate(day, inSameDayAs: today)
                let isFuture = day > today
                Button {
                    let on = store.toggleCheck(habit, on: day)
                    if on { Haptics.success() } else { Haptics.light() }
                } label: {
                    VStack(spacing: 4) {
                        Text(day.formatted(.dateTime.weekday(.narrow)))
                            .font(.caption.weight(isToday ? .bold : .regular))
                            .foregroundStyle(isToday ? Theme.primary : Theme.secondaryText)
                        ZStack {
                            Circle()
                                .fill(isDone ? Theme.primary : Theme.surfaceSecondary)
                            Circle()
                                .strokeBorder(isToday ? Theme.primary : (isDone ? Theme.outline : Theme.secondaryText.opacity(0.5)),
                                              lineWidth: isToday ? 2 : 1)
                            if isDone {
                                Image(systemName: "checkmark")
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(Theme.onPrimary)
                            }
                        }
                        .frame(width: 34, height: 34)
                    }
                    .frame(maxWidth: .infinity)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(isFuture)
                .opacity(isFuture ? 0.4 : 1)
                .accessibilityLabel(day.formatted(.dateTime.weekday(.wide)))
                .accessibilityValue(isDone ? "Done" : "Not done")
            }
        }
        .padding(.vertical, 4)
        .listRowBackground(Theme.surface)
    }
}
