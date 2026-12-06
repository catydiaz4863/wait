import SwiftUI

/// "Too much? Pick 3 for me": just these, everything else can wait.
struct PickThreeView: View {
    let now: Date

    @Environment(ItemStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var time: PickThree.Time = .auto
    @State private var energy: PickThree.Energy = .okay
    /// Shown until I ask for new ones, so checking one off doesn't make it vanish.
    @State private var picks: [PickThree.Pick] = []
    /// "Not this one", and the ones I finished, so "3 more" brings new things.
    @State private var skipped: Set<String> = []
    @State private var done: Set<String> = []

    private var window: PickThree.Window {
        PickThree.window(items: store.items, now: now, hours: store.dayHours(now: now), calendar: .current)
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(picks.isEmpty ? "Nothing fits right now" : allDone ? "That's it. You did it." : "Just these.")
                            .font(.title2.weight(.bold))
                        Text(subtitle)
                            .font(.subheadline)
                            .foregroundStyle(Theme.secondaryText)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.vertical, 4)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 0, leading: 4, bottom: 0, trailing: 0))
                }

                if !picks.isEmpty {
                    Section {
                        ForEach(Array(picks.enumerated()), id: \.element.id) { index, pick in
                            row(pick, number: index + 1)
                        }
                    } footer: {
                        Text(allDone ? "" : "Everything else can wait. Swipe one away if it's not happening.")
                    }
                }

                if allDone || picks.isEmpty {
                    Section {
                        Button {
                            skipped.formUnion(done)
                            refresh()
                        } label: {
                            Text(picks.isEmpty ? "Try again" : "Pick 3 more")
                                .font(.body.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                                .background(Theme.primary, in: Capsule())
                                .foregroundStyle(Theme.onPrimary)
                        }
                        .buttonStyle(.plain)
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets())
                    }
                }

                Section {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("How much time?")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Theme.secondaryText)
                        ChipPicker(options: PickThree.Time.choices, selection: $time, label: timeLabel)
                        Text("How are you feeling?")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Theme.secondaryText)
                        ChipPicker(options: PickThree.Energy.allCases, selection: $energy, label: \.label)
                    }
                    .padding(.vertical, 6)
                    .listRowBackground(Theme.surface)
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .foregroundStyle(Theme.text)
            .navigationTitle("Get your shit together")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .onAppear(perform: refresh)
            .onChange(of: time) { refresh() }
            .onChange(of: energy) { refresh() }
        }
        .tint(Theme.primary)
    }

    private var allDone: Bool {
        !picks.isEmpty && picks.allSatisfy { done.contains($0.id) }
    }

    private var subtitle: String {
        if picks.isEmpty {
            return energy == .low
                ? "Nothing small enough on your list. Rest is allowed too."
                : "Nothing on your list fits this much time. Try more time, or enjoy the break."
        }
        if allDone { return "Take a breath. Want three more, or are you good?" }
        if case .auto = time {
            let current = self.window
            if current.minutes < 15, let plan = current.before {
                return "\(plan.title) is coming up, so here's something quick."
            }
            return PickThree.describe(current) + " Start with the first one."
        }
        return "Start with the first one."
    }

    private func timeLabel(_ time: PickThree.Time) -> String {
        switch time {
        case .auto: return "Until my next thing"
        case .minutes(let minutes): return minutes >= 180 ? "Lots" : minutes >= 60 ? "\(minutes / 60) h" : "\(minutes) min"
        }
    }

    private func row(_ pick: PickThree.Pick, number: Int) -> some View {
        let isDone = done.contains(pick.id)
        return HStack(alignment: .firstTextBaseline, spacing: 12) {
            Button {
                toggle(pick)
            } label: {
                Image(systemName: isDone ? "checkmark.circle.fill" : "\(number).circle")
                    .font(.title2)
                    .foregroundStyle(isDone ? Theme.primary : Theme.icon)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(isDone ? "Mark as not done" : "Mark as done")

            VStack(alignment: .leading, spacing: 4) {
                Text(pick.item.title)
                    .font(.body.weight(.semibold))
                    .strikethrough(isDone)
                    .foregroundStyle(isDone ? Theme.secondaryText : Theme.text)
                Text("\(PickThree.label(minutes: pick.minutes)) · \(pick.reason)")
                    .font(.caption)
                    .foregroundStyle(Theme.secondaryText)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 6)
        .listRowBackground(Theme.surface)
        .swipeActions(edge: .trailing) {
            if !isDone {
                Button {
                    skipped.insert(pick.id)
                    replace(pick)
                } label: {
                    Label("Not this one", systemImage: "arrow.triangle.2.circlepath")
                }
                .tint(Theme.secondaryAction)
            }
        }
    }

    // MARK: - Actions

    private func refresh() {
        withAnimation {
            picks = PickThree.picks(
                store.items, time: time, energy: energy, skipping: skipped,
                now: now, hours: store.dayHours(now: now), calendar: .current)
            done = []
        }
    }

    /// Swaps one pick for the next best that isn't already showing.
    private func replace(_ pick: PickThree.Pick) {
        let showing = Set(picks.map(\.id))
        let next = PickThree.picks(
            store.items, time: time, energy: energy, skipping: skipped.union(showing),
            now: now, hours: store.dayHours(now: now), calendar: .current).first
        withAnimation {
            if let index = picks.firstIndex(of: pick) {
                if let next { picks[index] = next } else { picks.remove(at: index) }
            }
        }
    }

    private func toggle(_ pick: PickThree.Pick) {
        if done.contains(pick.id) {
            done.remove(pick.id)
            if let current = store.items.first(where: { $0.id == pick.id }) { store.reopen(current) }
        } else {
            done.insert(pick.id)
            if let current = store.items.first(where: { $0.id == pick.id }) {
                ItemRowActions.complete(current, store: store)
            }
        }
    }
}
