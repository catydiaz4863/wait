import SwiftUI

/// "What should I do now?" in the chat: wait. picks one thing that fits the time
/// before my next plan, says why, and offers Done or Something else. Worked out on
/// the phone (PickThree), no AI. The pick is live: finishing it brings the next one.
struct FocusAsk: Equatable {
    var skipping: Set<String> = []
    var energy: PickThree.Energy = .okay
    var time: PickThree.Time = .auto
    /// "Help me choose" (31.3): two that fit, I tap one, or ✨ You pick.
    var choosing = false
    /// The one I tapped: it comes first.
    var chosen: String?

    static let question = "What should I do now?"
    static let chooseQuestion = "Help me choose"

    /// "help me choose", "which first", "what first": two to pick from, on the phone.
    static func matchesChoose(_ text: String) -> Bool {
        let said = text.lowercased()
            .replacingOccurrences(of: "’", with: "'")
            .folding(options: .diacriticInsensitive, locale: nil)
        let phrases = ["help me choose", "help me pick", "help me decide", "which first", "what first",
                       "which one first", "which should i do", "ayudame a elegir", "cual primero"]
        return said.count < 80 && phrases.contains { said.contains($0) }
    }

    /// The picks with the one I chose first.
    static func ordered(_ picks: [PickThree.Pick], chosen: String?) -> [PickThree.Pick] {
        guard let chosen, let index = picks.firstIndex(where: { $0.item.id == chosen }) else { return picks }
        var out = picks
        out.insert(out.remove(at: index), at: 0)
        return out
    }

    /// "what should I do now", "I'm overwhelmed", "too much", "qué hago": answered on the phone.
    static func matches(_ text: String) -> Bool {
        let said = text.lowercased()
            .replacingOccurrences(of: "’", with: "'")
            .folding(options: .diacriticInsensitive, locale: nil)
        let phrases = ["what should i do", "what do i do now", "what to do now", "overwhelmed", "too much to do",
                       "it's too much", "its too much", "pick for me", "pick 3", "pick three", "where do i start",
                       "que hago", "que deberia hacer", "no se que hacer"]
        return said.count < 80 && phrases.contains { said.contains($0) }
    }
}

/// wait.'s answer: one thing, why, and what comes after it.
struct FocusBubble: View {
    let ask: FocusAsk
    /// Only the latest answer is live; older ones just say what they were.
    let live: Bool
    let change: (FocusAsk) -> Void
    let open: (Item) -> Void
    /// "Neither, something fun": the ✨ moods.
    var fun: (() -> Void)? = nil

    @Environment(ItemStore.self) private var store

    var body: some View {
        let now = Date()
        let hours = store.dayHours(now: now)
        let picks = FocusAsk.ordered(
            PickThree.picks(store.items, time: ask.time, energy: ask.energy, skipping: ask.skipping,
                            now: now, hours: hours, calendar: .current),
            chosen: ask.chosen)
        let window = PickThree.window(items: store.items, now: now, hours: hours, calendar: .current)

        WaitBubble {
            if !live {
                Text(ask.choosing ? "I helped you choose." : "I picked something for you.")
                    .foregroundStyle(Theme.secondaryText)
            } else if ask.choosing, picks.count >= 2 {
                chooser(Array(picks.prefix(2)))
            } else if let pick = picks.first {
                VStack(alignment: .leading, spacing: 12) {
                    Text(intro(window: window, now: now))
                    card(pick)
                    if picks.count > 1 {
                        Text("After that: \(picks[1].item.title)")
                            .font(.subheadline)
                            .foregroundStyle(Theme.secondaryText)
                    }
                    HStack(spacing: 8) {
                        chip(ask.energy == .low ? "I have energy" : "I'm low on energy") {
                            var next = ask
                            next.energy = ask.energy == .low ? .okay : .low
                            change(next)
                        }
                        chip(ask.time == .auto ? "I have more time" : "Just until my next thing") {
                            var next = ask
                            next.time = ask.time == .auto ? .minutes(PickThree.maxWindow) : .auto
                            change(next)
                        }
                    }
                }
            } else {
                VStack(alignment: .leading, spacing: 10) {
                    Text(ask.skipping.isEmpty
                         ? "Nothing needs you right now. Resting counts too ✨"
                         : "That's everything that fits right now.")
                    if !ask.skipping.isEmpty {
                        chip("Start over") { change(FocusAsk(energy: ask.energy, time: ask.time)) }
                    }
                }
            }
        }
    }

    /// "These two fit. Which one?" Tap one, ✨ You pick, or something fun.
    private func chooser(_ two: [PickThree.Pick]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("These two fit. Which one?")
            ForEach(two) { pick in
                Button {
                    var next = ask
                    next.choosing = false
                    next.chosen = pick.item.id
                    Haptics.light()
                    change(next)
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(pick.item.title)
                            .font(.body.weight(.semibold))
                            .foregroundStyle(Theme.text)
                        Text("About \(pick.minutes) min · \(pick.why)")
                            .font(.caption)
                            .foregroundStyle(Theme.secondaryText)
                    }
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                    .background(Theme.surface, in: RoundedRectangle(cornerRadius: 14))
                    .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Theme.inputBorder))
                }
                .buttonStyle(.plain)
            }
            HStack(spacing: 8) {
                chip("✨ You pick") {
                    var next = ask
                    next.choosing = false
                    change(next)
                }
                if let fun {
                    chip("Neither, something fun", action: fun)
                }
            }
        }
    }

    /// "You've got 16 min before Renew passport. Start with this one:"
    private func intro(window: PickThree.Window, now: Date) -> String {
        if ask.time == .auto, let before = window.before {
            return "You've got \(window.minutes) min before \(before.title). Start with this one:"
        }
        return ask.skipping.isEmpty ? "Just this one for now:" : "Okay, how about this one:"
    }

    private func card(_ pick: PickThree.Pick) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Button { open(pick.item) } label: {
                VStack(alignment: .leading, spacing: 4) {
                    Text(pick.item.title)
                        .font(.title3.weight(.bold))
                        .foregroundStyle(Theme.text)
                        .multilineTextAlignment(.leading)
                    Text("About \(pick.minutes) min · \(pick.why)")
                        .font(.subheadline)
                        .foregroundStyle(Theme.secondaryText)
                        .multilineTextAlignment(.leading)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.plain)
            HStack(spacing: 10) {
                Button {
                    store.complete(pick.item)
                    Haptics.success()
                    var next = ask
                    next.skipping.remove(pick.item.id)
                    change(next)  // the next pick shows
                } label: {
                    Text("Done")
                        .font(.body.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(Theme.primary, in: RoundedRectangle(cornerRadius: 14))
                        .foregroundStyle(Theme.onPrimary)
                }
                Button {
                    var next = ask
                    next.skipping.insert(pick.item.id)
                    Haptics.light()
                    change(next)
                } label: {
                    Text("Show me another")
                        .font(.body.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(Theme.surfaceSecondary, in: RoundedRectangle(cornerRadius: 14))
                        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Theme.outline))
                        .foregroundStyle(Theme.text)
                }
            }
            .buttonStyle(.plain)
        }
        .padding(14)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(Theme.inputBorder))
    }

    private func chip(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .overlay(Capsule().strokeBorder(Theme.inputBorder))
                .foregroundStyle(Theme.text)
        }
        .buttonStyle(.plain)
    }
}
