import SwiftUI

/// Home's habits row. Tap a habit when I did it today, tap again to undo; hold for
/// more. Right after a tap, one kind line says how the week is going.
struct HabitsSection: View {
    let now: Date

    @Environment(ItemStore.self) private var store
    @State private var opened: Habit?
    @State private var editing: HabitEditorView.Target?
    /// The habit I just checked, so the line under the row can talk about it.
    @State private var lastLogged: String?
    /// Reached ⭐ for the first time.
    @State private var celebrating: Habit?

    var body: some View {
        Section {
            VStack(alignment: .leading, spacing: 10) {
                if store.habits.isEmpty {
                    Button { editing = .new } label: {
                        Label("Start a habit", systemImage: "leaf")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Theme.primary)
                    }
                    .buttonStyle(.borderless)
                } else {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(store.habits.prefix(ItemStore.habitLimit)) { habit in
                                chip(habit)
                            }
                            if store.habits.count < ItemStore.habitLimit {
                                Button { editing = .new } label: {
                                    Image(systemName: "plus")
                                        .font(.subheadline.weight(.semibold))
                                        .frame(width: 44, height: 44)
                                        .background(Theme.surfaceSecondary, in: Circle())
                                        .overlay(Circle().strokeBorder(Theme.outline))
                                        .foregroundStyle(Theme.text)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("New habit")
                            }
                        }
                        .padding(.vertical, 2)
                    }
                    footer
                }
            }
            .padding(.vertical, 4)
            .listRowBackground(Theme.surface)
            .sheet(item: $opened) { habit in
                HabitSheet(habitId: habit.id)
                    .environment(store)
                    .presentationDragIndicator(.visible)
            }
            .sheet(item: $editing) { target in
                HabitEditorView(target: target)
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
                .strokeBorder(done ? Theme.primary : Theme.outline, lineWidth: done ? 1.5 : 1))
            .foregroundStyle(done ? Theme.onPrimarySoft : Theme.text)
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button { opened = habit } label: {
                Label("How it's going", systemImage: "chart.line.uptrend.xyaxis")
            }
            Button { editing = .edit(habit) } label: {
                Label("Edit", systemImage: "pencil")
            }
        }
        .accessibilityLabel("\(habit.name), \(progress.thisWeek) of \(progress.target) this week")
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
                footerLine("\(habit.emoji) \(progress.thisWeek) of \(progress.target) this week. \(progress.message)")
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
