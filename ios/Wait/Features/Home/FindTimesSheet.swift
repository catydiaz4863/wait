import SwiftUI

/// Find times, a few at a time (section 30). "Pick a few": tick which ones (the top 3 come
/// ticked) and roughly when. "✨ You decide": asks first, then shows the plan for the top 3
/// over the next month. Nothing is saved until I say so.
struct FindTimesSheet: View {
    enum Mode: Identifiable {
        case pick, decide
        var id: Self { self }
    }

    @Environment(ItemStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let mode: Mode
    let now: Date
    /// Saved: Home shows what moved, with Undo.
    let onSaved: (CaptureResult) -> Void

    @AppStorage(FindTimes.skipAskKey) private var skipAsk = false
    @State private var ticked: Set<String> = []
    @State private var showsAll = false
    @State private var when = FindTimes.When.thisWeek
    @State private var pickedDay = Date()
    @State private var agreed = false
    @State private var dontAskAgain = false
    /// The times to look at before saving.
    @State private var planned: [Item]?

    private var calendar: Calendar { .current }
    private var needing: [Item] { FindTimes.ranked(store.needingTimes, now: now, calendar: calendar) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if let planned {
                    planView(planned)
                } else if mode == .pick {
                    pickView
                } else if skipAsk || agreed {
                    Color.clear.onAppear(perform: decide)
                } else {
                    askView
                }
            }
            .padding(20)
        }
        .background(Theme.background)
        .foregroundStyle(Theme.text)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .onAppear {
            ticked = Set(FindTimes.top(store.needingTimes, now: now, calendar: calendar).map(\.id))
        }
    }

    // MARK: - Pick a few (30.2)

    private var pickView: some View {
        let shown = showsAll ? needing : Array(needing.prefix(5))
        return VStack(alignment: .leading, spacing: 14) {
            Text("Which ones should get a time?")
                .font(.title2.weight(.bold))
            Text("The \(min(FindTimes.topCount, needing.count)) that matter most are picked. Change it any way you like.")
                .font(.subheadline)
                .foregroundStyle(Theme.secondaryText)
            VStack(spacing: 0) {
                ForEach(shown) { item in
                    tickRow(item)
                    Divider()
                }
                if needing.count > shown.count {
                    Button("+ \(needing.count - shown.count) more") { withAnimation { showsAll = true } }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.primary)
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                }
            }
            whenPicker
            Button {
                planned = store.planTimes(needing.filter { ticked.contains($0.id) }, when: currentWhen, now: now)
                Haptics.light()
            } label: {
                Text(ticked.count == 1 ? "Find a time for 1" : "Find times for \(ticked.count)")
                    .font(.body.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .background(Theme.primary, in: Capsule())
                    .foregroundStyle(Theme.onPrimary)
            }
            .buttonStyle(.plain)
            .disabled(ticked.isEmpty)
            .opacity(ticked.isEmpty ? 0.5 : 1)
        }
    }

    private func tickRow(_ item: Item) -> some View {
        let on = ticked.contains(item.id)
        return Button {
            if on { ticked.remove(item.id) } else { ticked.insert(item.id) }
            Haptics.tap()
        } label: {
            HStack(spacing: 12) {
                Image(systemName: on ? "checkmark.circle.fill" : "circle")
                    .font(.title2)
                    .foregroundStyle(on ? Theme.primary : Theme.secondaryText)
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.title)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(Theme.text)
                        .lineLimit(2)
                    Text(rowDetail(item))
                        .font(.caption)
                        .foregroundStyle(Theme.secondaryText)
                }
                Spacer(minLength: 0)
            }
            .frame(minHeight: 52)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    /// "⭐ Has to happen · about 1 hour", "Saturday · 30 minutes"
    private func rowDetail(_ item: Item) -> String {
        var parts: [String] = []
        if item.importance == .must { parts.append("⭐ Has to happen") }
        else if item.kind == .money { parts.append("💸 Money") }
        if item.timePrecision != .none, let start = item.startAt {
            parts.append(ItemFormat.shortDay(start, now: now))
        }
        parts.append("about " + Self.length(PickThree.estimate(item)))
        return parts.joined(separator: " · ")
    }

    /// "Roughly when?" This week, Next week, This month, Pick a day.
    private var whenPicker: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("ROUGHLY WHEN?")
                .font(.caption.weight(.bold))
                .tracking(0.6)
                .foregroundStyle(Theme.secondaryText)
            HStack(spacing: 6) {
                ForEach([FindTimes.When.thisWeek, .nextWeek, .thisMonth, .day(pickedDay)], id: \.label) { option in
                    let selected = option.label == when.label
                    Button {
                        when = option
                        Haptics.tap()
                    } label: {
                        Text(option.label)
                            .font(.footnote.weight(.semibold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                            .padding(.horizontal, 10)
                            .frame(minHeight: 36)
                            .background(selected ? Theme.primary : Theme.surface, in: Capsule())
                            .foregroundStyle(selected ? Theme.onPrimary : Theme.text)
                            .overlay(Capsule().strokeBorder(Theme.primary.opacity(selected ? 0 : 0.2)))
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
            if case .day = when {
                DatePicker("Day", selection: $pickedDay, in: calendar.startOfDay(for: now)...,
                           displayedComponents: .date)
                    .font(.subheadline)
            }
            Text("To-dos that already have a day keep it.")
                .font(.caption)
                .foregroundStyle(Theme.secondaryText)
        }
    }

    private var currentWhen: FindTimes.When {
        if case .day = when { return .day(pickedDay) }
        return when
    }

    // MARK: - You decide (30.4)

    private var askView: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("✨ Decide for me?")
                .font(.title2.weight(.bold))
            Text("I'll pick times for your **\(min(FindTimes.topCount, needing.count)) most important** to-dos, in your free time over the next month.")
                .font(.body)
            VStack(alignment: .leading, spacing: 8) {
                Text("✅ You see every time before it's saved")
                Text("✏️ Change any of them")
                Text("🔒 Never moves set plans or friends' stuff")
            }
            .font(.subheadline)
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            HStack(spacing: 8) {
                Button {
                    if dontAskAgain { skipAsk = true }
                    agreed = true
                } label: {
                    Text("Yes, decide")
                        .font(.body.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 48)
                        .background(Theme.primary, in: Capsule())
                        .foregroundStyle(Theme.onPrimary)
                }
                Button { dismiss() } label: {
                    Text("Not now")
                        .font(.body.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 48)
                        .background(Theme.surface, in: Capsule())
                        .foregroundStyle(Theme.text)
                        .overlay(Capsule().strokeBorder(Theme.primary.opacity(0.2)))
                }
            }
            .buttonStyle(.plain)
            Toggle("Don't ask next time", isOn: $dontAskAgain)
                .font(.subheadline)
                .foregroundStyle(Theme.secondaryText)
        }
    }

    private func decide() {
        when = .thisMonth
        planned = store.planTimes(FindTimes.top(store.needingTimes, now: now, calendar: calendar),
                                  when: .thisMonth, now: now)
    }

    // MARK: - The plan (30.5)

    private func planView(_ plan: [Item]) -> some View {
        let wanted = mode == .pick ? ticked.count : min(FindTimes.topCount, needing.count)
        return VStack(alignment: .leading, spacing: 14) {
            Text(plan.isEmpty ? "No free time there" : "✨ Here's the plan")
                .font(.title2.weight(.bold))
            if plan.isEmpty {
                Text("Try another “Roughly when?”, or move something to make room.")
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondaryText)
            }
            VStack(spacing: 0) {
                ForEach(plan) { item in
                    planRow(item, in: plan)
                    Divider()
                }
            }
            if !plan.isEmpty && plan.count < wanted {
                Text("Couldn't fit \(wanted - plan.count) of them. They stay where they are.")
                    .font(.footnote)
                    .foregroundStyle(Theme.secondaryText)
            }
            HStack(spacing: 8) {
                if !plan.isEmpty {
                    Button {
                        let result = store.applyTimes(plan, now: now)
                        Haptics.success()
                        onSaved(result)
                        dismiss()
                    } label: {
                        Text("Looks good")
                            .font(.body.weight(.semibold))
                            .frame(maxWidth: .infinity, minHeight: 48)
                            .background(Theme.primary, in: Capsule())
                            .foregroundStyle(Theme.onPrimary)
                    }
                }
                Button {
                    if mode == .pick { planned = nil } else { dismiss() }
                } label: {
                    Text(mode == .pick ? "Back" : "Never mind")
                        .font(.body.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 48)
                        .background(Theme.surface, in: Capsule())
                        .foregroundStyle(Theme.text)
                        .overlay(Capsule().strokeBorder(Theme.primary.opacity(0.2)))
                }
            }
            .buttonStyle(.plain)
            let rest = needing.count - plan.count
            if rest > 0 {
                Text(rest == 1 ? "1 more without a time stays where it is."
                               : "\(rest) more without a time stay where they are.")
                    .font(.footnote)
                    .foregroundStyle(Theme.secondaryText)
            }
        }
    }

    private func planRow(_ item: Item, in plan: [Item]) -> some View {
        let original = store.items.first { $0.id == item.id } ?? item
        let others = FindTimes.alternatives(for: original, planned: plan, when: currentWhen,
                                            among: store.itemsWithWork(now: now, calendar: calendar),
                                            hours: store.dayHours(now: now), now: now, calendar: calendar)
        return HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title)
                    .font(.body.weight(.semibold))
                    .lineLimit(2)
                Text(item.startAt.map(timeText(_:)) ?? "")
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondaryText)
                    .monospacedDigit()
            }
            Spacer(minLength: 0)
            if !others.isEmpty {
                Menu {
                    ForEach(others, id: \.self) { start in
                        Button(timeText(start)) {
                            withAnimation { planned = FindTimes.move(item.id, to: start, in: plan) }
                        }
                    }
                } label: {
                    Text("Change")
                        .font(.footnote.weight(.semibold))
                        .padding(.horizontal, 12)
                        .frame(minHeight: 32)
                        .background(Theme.primarySoft, in: Capsule())
                        .foregroundStyle(Theme.text)
                }
                .accessibilityLabel("Change the time for \(item.title)")
            }
        }
        .frame(minHeight: 56)
    }

    /// "Sat, Dec 19 · 11:00 AM", "Today · 5:15 PM"
    private func timeText(_ start: Date) -> String {
        ItemFormat.shortDay(start, now: now) + " · " + start.formatted(date: .omitted, time: .shortened)
    }

    static func length(_ minutes: Int) -> String {
        if minutes >= 60, minutes % 60 == 0 { return minutes == 60 ? "1 hour" : "\(minutes / 60) hours" }
        return "\(minutes) minutes"
    }
}
