import SwiftUI

/// "Too much? Pick 3 for me": the whole list can wait; do these 3, one at a time.
/// One big card says what to do right now and why, with "I did it" and "Skip this one".
/// The other two wait underneath; finished ones collapse into "Done".
struct PickThreeView: View {
    let now: Date

    @Environment(ItemStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var time: PickThree.Time = .auto
    @State private var energy: PickThree.Energy = .okay
    /// Kept until I ask for new ones, so finishing one doesn't reshuffle the rest.
    @State private var picks: [PickThree.Pick] = []
    /// Ids I finished, in order.
    @State private var finished: [String] = []
    /// "Skip this one" and earlier rounds, so new picks are new things.
    @State private var skipped: Set<String> = []
    @State private var showsOptions = false

    private var current: PickThree.Pick? { picks.first { !finished.contains($0.id) } }
    private var upcoming: [PickThree.Pick] {
        picks.filter { !finished.contains($0.id) }.dropFirst().map { $0 }
    }
    private var done: [PickThree.Pick] { finished.compactMap { id in picks.first { $0.id == id } } }
    private var allDone: Bool { !picks.isEmpty && current == nil }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    intro
                    if let current {
                        nowCard(current)
                    } else if allDone {
                        finishedCard
                    } else {
                        nothingFitsCard
                    }
                    if !upcoming.isEmpty { thenList }
                    if !done.isEmpty { doneList }
                    options
                }
                .padding(20)
            }
            .background(Theme.background)
            .foregroundStyle(Theme.text)
            .navigationTitle("Pick 3 for me")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Close") { dismiss() }
                }
            }
            .onAppear { refresh() }
            .onChange(of: time) { refresh() }
            .onChange(of: energy) { refresh() }
        }
        .tint(Theme.primary)
    }

    // MARK: - Pieces

    /// Why I'm here and what this is.
    private var intro: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(allDone ? "You did it." : "Let's get your shit together.")
                .font(.title2.weight(.bold))
            Text(introText)
                .font(.subheadline)
                .foregroundStyle(Theme.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
            if !picks.isEmpty {
                StepDots(total: picks.count, done: finished.count)
                    .padding(.top, 4)
            }
        }
    }

    private var introText: String {
        if allDone { return "\(done.count) off your plate. Everything else can still wait." }
        if picks.isEmpty { return "" }
        let count = picks.count == 1 ? "1 thing" : "\(picks.count) things"
        return "Your whole list can wait. I picked \(count) that fit your time. Do them one at a time, starting here."
    }

    /// The one thing to do right now.
    private func nowCard(_ pick: PickThree.Pick) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("RIGHT NOW · \(finished.count + 1) OF \(picks.count)")
                .font(.caption.weight(.bold))
                .foregroundStyle(Theme.onComplementary)
            Text(pick.item.title)
                .font(.title3.weight(.bold))
                .fixedSize(horizontal: false, vertical: true)
            Label {
                Text("\(PickThree.label(minutes: pick.minutes)). \(pick.why)")
            } icon: {
                Image(systemName: "lightbulb")
            }
            .font(.subheadline)
            .foregroundStyle(Theme.secondaryText)
            .fixedSize(horizontal: false, vertical: true)

            Button { finish(pick) } label: {
                Label("I did it", systemImage: "checkmark")
                    .font(.body.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 13)
                    .background(Theme.primary, in: Capsule())
                    .foregroundStyle(Theme.onPrimary)
            }
            .buttonStyle(.plain)

            Button { skip(pick) } label: {
                Text("Skip this one")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                    .foregroundStyle(Theme.primary)
            }
            .buttonStyle(.plain)
            .accessibilityHint("Swaps it for something else. It stays on your list.")
        }
        .padding(18)
        .background(Theme.complementarySoft, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Theme.outline))
    }

    private var finishedCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Take a breath. Want 3 more, or are you good for now?")
                .font(.body)
                .fixedSize(horizontal: false, vertical: true)
            Button {
                skipped.formUnion(finished)
                refresh()
            } label: {
                Text("Pick 3 more")
                    .font(.body.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 13)
                    .background(Theme.primary, in: Capsule())
                    .foregroundStyle(Theme.onPrimary)
            }
            .buttonStyle(.plain)
            Button { dismiss() } label: {
                Text("I'm good")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                    .foregroundStyle(Theme.primary)
            }
            .buttonStyle(.plain)
        }
        .padding(18)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Theme.border))
    }

    private var nothingFitsCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Nothing fits right now")
                .font(.headline)
            Text(energy == .low
                 ? "Nothing on your list is small enough. Rest is allowed too."
                 : "Nothing on your list fits this much time. Try more time below, or enjoy the break.")
                .font(.subheadline)
                .foregroundStyle(Theme.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Theme.border))
    }

    /// What comes after this one.
    private var thenList: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("THEN")
                .font(.caption.weight(.bold))
                .foregroundStyle(Theme.secondaryText)
            ForEach(upcoming) { pick in
                HStack(spacing: 12) {
                    Image(systemName: "circle")
                        .foregroundStyle(Theme.icon)
                    Text(pick.item.title)
                        .lineLimit(2)
                    Spacer(minLength: 0)
                    Text(PickThree.label(minutes: pick.minutes))
                        .font(.caption)
                        .foregroundStyle(Theme.secondaryText)
                }
                .font(.subheadline)
            }
        }
    }

    /// Finished this round; tap to undo.
    private var doneList: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("DONE")
                .font(.caption.weight(.bold))
                .foregroundStyle(Theme.secondaryText)
            ForEach(done) { pick in
                Button { undo(pick) } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(Theme.primary)
                        Text(pick.item.title)
                            .strikethrough()
                            .foregroundStyle(Theme.secondaryText)
                            .lineLimit(1)
                        Spacer(minLength: 0)
                        Text("Undo")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Theme.primary)
                    }
                    .font(.subheadline)
                }
                .buttonStyle(.plain)
            }
        }
    }

    /// Time and energy, tucked away: the defaults are usually right.
    private var options: some View {
        DisclosureGroup(isExpanded: $showsOptions) {
            VStack(alignment: .leading, spacing: 10) {
                Text("How much time?")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Theme.secondaryText)
                ChipPicker(options: PickThree.Time.choices, selection: $time, label: timeLabel)
                Text("How are you feeling?")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Theme.secondaryText)
                ChipPicker(options: PickThree.Energy.allCases, selection: $energy, label: \.label)
            }
            .padding(.top, 8)
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text("Not right? Change time or energy")
                    .font(.subheadline.weight(.semibold))
                Text(optionsSummary)
                    .font(.caption)
                    .foregroundStyle(Theme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(16)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Theme.border))
    }

    private var optionsSummary: String {
        let timeText: String
        switch time {
        case .auto:
            timeText = PickThree.describe(
                PickThree.window(items: store.items, now: now, hours: store.dayHours(now: now), calendar: .current))
        case .minutes:
            timeText = "Using \(timeLabel(time).lowercased())."
        }
        return timeText + (energy == .low ? " Low energy: small things only." : "")
    }

    private func timeLabel(_ time: PickThree.Time) -> String {
        switch time {
        case .auto: return "Until my next thing"
        case .minutes(let minutes): return minutes >= 180 ? "Lots" : minutes >= 60 ? "\(minutes / 60) h" : "\(minutes) min"
        }
    }

    // MARK: - Actions

    private func refresh() {
        withAnimation {
            picks = PickThree.picks(
                store.items, time: time, energy: energy, skipping: skipped,
                now: now, hours: store.dayHours(now: now), calendar: .current)
            finished = []
        }
    }

    private func finish(_ pick: PickThree.Pick) {
        if let item = store.items.first(where: { $0.id == pick.id }) {
            ItemRowActions.complete(item, store: store)
        }
        withAnimation(.snappy) { finished.append(pick.id) }
    }

    private func undo(_ pick: PickThree.Pick) {
        if let item = store.items.first(where: { $0.id == pick.id }) { store.reopen(item) }
        withAnimation(.snappy) { finished.removeAll { $0 == pick.id } }
    }

    /// Swaps this one for the next best thing that isn't showing. It stays on my list.
    private func skip(_ pick: PickThree.Pick) {
        skipped.insert(pick.id)
        let showing = Set(picks.map(\.id))
        let next = PickThree.picks(
            store.items, time: time, energy: energy, skipping: skipped.union(showing),
            now: now, hours: store.dayHours(now: now), calendar: .current).first
        Haptics.light()
        withAnimation(.snappy) {
            guard let index = picks.firstIndex(of: pick) else { return }
            if let next { picks[index] = next } else { picks.remove(at: index) }
        }
    }
}

/// ● ● ○: how far through the 3 I am.
private struct StepDots: View {
    let total: Int
    let done: Int

    var body: some View {
        HStack(spacing: 6) {
            ForEach(0..<total, id: \.self) { index in
                Capsule()
                    .fill(index < done ? Theme.primary : Theme.surfaceSecondary)
                    .overlay(Capsule().strokeBorder(index < done ? .clear : Theme.strongBorder, lineWidth: 1))
                    .frame(width: index == done ? 22 : 10, height: 10)
            }
        }
        .animation(.snappy, value: done)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(done) of \(total) done")
    }
}
