import Foundation

/// How pushy a wake-up is: how often it checks in and how soon the alarm comes back.
enum WakeStrictness: String, Codable, CaseIterable, Identifiable {
    /// Someone in my ear: every 2 minutes, alarm after 1 minute of silence.
    case strict
    /// Every 3 minutes, then every 5; alarm after 2 (recommended).
    case regular
    /// Just a little push: every 7 minutes, alarm after 4.
    case light

    var id: String { rawValue }

    var title: String {
        switch self {
        case .strict: return "🔥 In my ear"
        case .regular: return "⭐ Regular"
        case .light: return "🌤 Light push"
        }
    }

    var detail: String {
        switch self {
        case .strict: return "Every 2 min. Miss one and the alarm's back after 1 min."
        case .regular: return "Every 3 min, then 5. Alarm after 2 min. Recommended."
        case .light: return "Every 7 min. Alarm after 4 min."
        }
    }

    /// No answer this long after a check-in and the alarm goes off again.
    var grace: TimeInterval {
        switch self {
        case .strict: return 60
        case .regular: return 2 * 60
        case .light: return 4 * 60
        }
    }

    /// How often a missed check-in rings again.
    var ringEvery: TimeInterval {
        self == .strict ? 2 * 60 : 3 * 60
    }

    /// "5 more min 😩" gets this long.
    var snooze: TimeInterval {
        switch self {
        case .strict: return 2 * 60
        case .regular: return 3 * 60
        case .light: return 5 * 60
        }
    }

    /// Answers needed before it can say bye (when there's a chat at all).
    var requiredSteps: Int { self == .light ? 3 : 5 }
}

/// How I answer: buttons while I'm sleepy, then typing; or typing from the start.
enum WakeAnswerStyle: String, Codable, CaseIterable, Identifiable {
    case buttonsFirst
    case typingOnly

    var id: String { rawValue }

    var title: String {
        switch self {
        case .buttonsFirst: return "Buttons, then typing"
        case .typingOnly: return "Typing only"
        }
    }
}

/// What I said I'm doing ("doing my makeup", "en la ducha", "at my desk"), so the
/// chat reacts to it. Understood on the phone from common words, no AI.
enum WakeStatus: String, Codable, CaseIterable {
    case teeth, gettingReady, shower, dressing, breakfast, rushing, leaving, atDesk

    /// Chips in the chat, as they're sent.
    var chip: String {
        switch self {
        case .teeth: return "🪥 Brushing my teeth"
        case .gettingReady: return "💄 Doing my hair/makeup"
        case .shower: return "🚿 In the shower"
        case .dressing: return "👕 Getting dressed"
        case .breakfast: return "🍳 Eating breakfast"
        case .rushing: return "🏃 Rushing"
        case .leaving: return "🚗 Leaving now"
        case .atDesk: return "💻 At my desk"
        }
    }

    /// Up for sure: the chat says bye.
    var ends: Bool { self == .leaving || self == .atDesk }

    /// Sitting still on purpose (makeup at the vanity): no "you're not moving" nagging.
    var stillOnPurpose: Bool { self == .gettingReady || self == .shower || self == .atDesk }

    /// Checked in this order: the ones that end it first ("leaving after breakfast" = leaving).
    private static let words: [(WakeStatus, [String])] = [
        (.atDesk, ["at my desk", "at the desk", "at my computer", "logged on", "logged in", "logging in",
                   "logging on", "clocked in", "on a call", "in a meeting", "on a meeting", "started work",
                   "starting work", "working now", "at work", "en mi escritorio", "en la compu", "conectada",
                   "conectado", "en una llamada", "en una junta", "en una reunion", "ya estoy trabajando",
                   "en el trabajo"]),
        (.leaving, ["leaving", "on my way", "omw", "heading out", "out the door", "walking out", "in the car",
                    "driving", "in an uber", "on the bus", "on the train", "saliendo", "en camino", "ya sali",
                    "manejando", "en el carro", "en el coche", "voy para alla"]),
        (.shower, ["shower", "showering", "bath", "ducha", "duchando", "banandome", "me estoy banando",
                   "en el bano"]),
        (.rushing, ["rushing", "running late", "in a hurry", "hurry", "so late", "late af", "apurada",
                    "apurado", "de prisa", "con prisa", "voy tarde", "llego tarde"]),
        (.teeth, ["teeth", "brushing", "toothbrush", "floss", "dientes", "cepillando", "lavando la cara",
                  "washing my face"]),
        (.gettingReady, ["makeup", "make up", "doing my hair", "my hair", "skincare", "skin care", "vanity",
                         "shaving", "getting ready", "maquillaje", "maquillando", "maquillandome", "peinando",
                         "peinandome", "el pelo", "el cabello", "arreglando", "arreglandome", "rasurando",
                         "afeitando"]),
        (.dressing, ["getting dressed", "dressed", "dressing", "outfit", "clothes", "vistiendo", "vistiendome",
                     "cambiando", "cambiandome", "la ropa"]),
        (.breakfast, ["breakfast", "coffee", "eating", "cooking", "making food", "desayun", "cafe", "comiendo",
                      "cocinando"]),
    ]

    /// What an answer says I'm doing, if anything.
    static func find(in text: String) -> WakeStatus? {
        // Whole words only ("eating", not "repeating"), accents and case ignored.
        let plain = text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).lowercased()
            .replacingOccurrences(of: "'", with: "").replacingOccurrences(of: "’", with: "")
        let folded = " " + plain.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).joined(separator: " ") + " "
        for (status, phrases) in words where phrases.contains(where: { folded.contains(" " + $0) }) {
            return status
        }
        return nil
    }

    /// What wait. says right away.
    func acknowledgment(firstShower: Bool) -> String {
        switch self {
        case .teeth: return "Minty fresh 🪥"
        case .gettingReady: return "Ooh, getting cute 💄 I won't bug you about steps."
        case .shower: return firstShower
            ? "Enjoy the shower 🚿 I'll check back in 10."
            : "Another shower? 👀 Nice try. Same check-ins as before."
        case .dressing: return "Outfit time ✨"
        case .breakfast: return "Good, eat something 🍳"
        case .rushing: return "Got it, I'll keep it quick 🏃 Just tap."
        case .leaving: return "You're out the door 🚗 Go get 'em ✨"
        case .atDesk: return "At your desk, love that 💻 Have a good one ✨"
        }
    }

    /// The 10-minute pass while I can't reach my phone.
    static let showerPass: TimeInterval = 10 * 60
}
