import SwiftUI

/// One stage (55): "Want to read", "Reading", "Read". Each stage says how its things show
/// on the list (Show, Fold, Hide). Folded and hidden ones count as done (`finished`), so on
/// a list that doesn't keep what's done they leave the next day. A stage has a name, an
/// emoji, or both, never neither, and can have its own color.
struct ListStage: Codable, Equatable, Hashable, Identifiable {
    /// How a stage's things show on the list.
    enum Look: String, Codable, CaseIterable {
        /// A normal section.
        case show
        /// Tucked at the bottom, one tap to open ("Read", "Got the job").
        case fold
        /// Off the list: only search, or the small "2 hidden" line, finds them ("Not again").
        case hide

        var label: String {
            switch self {
            case .show: return "Show"
            case .fold: return "Fold"
            case .hide: return "Hide"
            }
        }
    }

    var id: String = UUID().uuidString
    var name: String
    /// Done-ness: true for Fold and Hide. Kept so older builds still fold what's done.
    var finished = false
    /// 😀 Its emoji, if any: "🍳 Made it", or just "🍳".
    var emoji: String?
    /// Its color, as "RRGGBB". Nil: the usual one for where it is in the order.
    var color: String?
    /// Set by newer builds. Nil (older lists): finished ones fold, the rest show.
    var shows: Look?

    init(id: String = UUID().uuidString, name: String, finished: Bool = false,
         emoji: String? = nil, color: String? = nil, shows: Look? = nil) {
        self.id = id
        self.name = name
        self.emoji = emoji
        self.color = color
        self.shows = shows
        self.finished = shows.map { $0 != .show } ?? finished
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        name = (try? c.decodeIfPresent(String.self, forKey: .name)) ?? ""
        finished = (try? c.decodeIfPresent(Bool.self, forKey: .finished)) ?? false
        emoji = (try? c.decodeIfPresent(String.self, forKey: .emoji)).flatMap { $0 }.flatMap { $0.isEmpty ? nil : $0 }
        color = (try? c.decodeIfPresent(String.self, forKey: .color)).flatMap { $0 }
        shows = (try? c.decodeIfPresent(Look.self, forKey: .shows)).flatMap { $0 }
    }

    /// How its things show: Show, Fold or Hide.
    var look: Look {
        get { shows ?? (finished ? .fold : .show) }
        set {
            shows = newValue
            finished = newValue != .show
        }
    }

    /// "🍳 Made it", "🍳" or "Made it".
    var label: String {
        [emoji ?? "", name.trimmingCharacters(in: .whitespacesAndNewlines)]
            .filter { !$0.isEmpty }.joined(separator: " ")
    }

    /// Its name in words for the chat ("Made it"), or its emoji when it has no name.
    var spoken: String {
        let typed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return typed.isEmpty ? label : typed
    }

    /// No name and no emoji: not allowed.
    var isBlank: Bool { label.isEmpty }
}

/// A ready set (55.1): only a starting point, every name can change.
struct StageSet: Identifiable, Equatable {
    let name: String
    let emoji: String
    let stages: [ListStage]
    var id: String { name }

    /// "🍳 Made it" → emoji and name; looks after the last arrow: "📚 Read" fold.
    private static func set(_ name: String, _ emoji: String, _ stages: [(String, String, ListStage.Look)]) -> StageSet {
        StageSet(name: name, emoji: emoji,
                 stages: stages.map { ListStage(name: $0.1, emoji: $0.0, shows: $0.2) })
    }

    static let ready: [StageSet] = [
        set("Simple", "✅", [("📝", "To do", .show), ("⏳", "Doing", .show), ("✅", "Done", .fold), ("🚫", "Didn't do", .hide)]),
        set("Reading", "📚", [("👀", "Want to read", .show), ("📖", "Reading", .show), ("✅", "Read", .fold),
                              ("🚫", "Didn't finish", .hide)]),
        set("Recipes", "🍳", [("👀", "Want to try", .show), ("🍳", "Made it", .show), ("⭐", "Go-to", .show),
                              ("👎", "Not again", .hide)]),
        set("Watching", "🎬", [("👀", "Want to watch", .show), ("🍿", "Watching", .show), ("✅", "Watched", .fold)]),
        set("Places", "📍", [("👀", "Want to go", .show), ("📍", "Been", .show), ("⭐", "Would go back", .show),
                             ("👎", "Not for me", .hide)]),
        set("Job hunt", "💼", [("📨", "Applied", .show), ("🗣️", "Interviewed", .show), ("🎉", "Offer", .show),
                               ("🚫", "Didn't get it", .hide)]),
        set("Gifts", "🎁", [("💡", "Idea", .show), ("🛍️", "Bought", .show), ("🎀", "Wrapped", .show), ("🎁", "Given", .fold)]),
    ]

    /// ＋ Make your own stages: a start to rename.
    static var own: [ListStage] { [ListStage(name: "To do", shows: .show), ListStage(name: "Done", shows: .fold)] }

    /// The same set again with fresh ids, so two lists never share stage ids.
    func fresh() -> [ListStage] {
        stages.map { ListStage(name: $0.name, finished: $0.finished, emoji: $0.emoji, color: $0.color, shows: $0.shows) }
    }
}

/// Where things are, and what's next (55.3, 55.4).
enum ListStages {
    /// A thing's stage: the one it has; or, if that's gone or it never had one, the first
    /// finished one when it's done, else the first.
    static func current(_ entry: ListEntry, in stages: [ListStage]) -> ListStage? {
        if let id = entry.stage, let found = stages.first(where: { $0.id == id }) { return found }
        if entry.isDone { return stages.first(where: \.finished) ?? stages.last }
        return stages.first { !$0.finished } ?? stages.first
    }

    /// Swipe right: the next one, in order. Nil at the end.
    static func next(after stage: ListStage, in stages: [ListStage]) -> ListStage? {
        guard let at = stages.firstIndex(of: stage), at + 1 < stages.count else { return nil }
        return stages[at + 1]
    }

    /// The list's sections (55.3): in the order set in the stage settings, finished ones last.
    /// Things keep the order they come in, so a sort works inside each stage.
    static func sections(_ entries: [ListEntry], stages: [ListStage]) -> [(stage: ListStage, entries: [ListEntry])] {
        let going = stages.filter { !$0.finished }
        let finished = stages.filter(\.finished)
        return (going + finished).compactMap { stage in
            let here = entries.filter { current($0, in: stages)?.id == stage.id }
            return here.isEmpty ? nil : (stage, here)
        }
    }

    /// "Read 12 · Didn't finish 2".
    static func finishedCounts(_ entries: [ListEntry], stages: [ListStage]) -> String {
        stages.filter(\.finished).compactMap { stage in
            let n = entries.filter { current($0, in: stages)?.id == stage.id }.count
            return n == 0 ? nil : "\(stage.spoken) \(n)"
        }.joined(separator: " · ")
    }

    /// How the list lays out by stage: Show sections, then Fold ones, then what's hidden,
    /// each in the order set in the stage settings. Things keep the order they come in, so
    /// a sort (Newest, Top rated…) works inside each stage. Empty stages don't show.
    struct Layout {
        var shown: [(stage: ListStage, entries: [ListEntry])] = []
        var folded: [(stage: ListStage, entries: [ListEntry])] = []
        var hidden: [(stage: ListStage, entries: [ListEntry])] = []
        var hiddenCount: Int { hidden.reduce(0) { $0 + $1.entries.count } }
    }

    static func layout(_ entries: [ListEntry], stages: [ListStage]) -> Layout {
        func here(_ stage: ListStage) -> (stage: ListStage, entries: [ListEntry])? {
            let found = entries.filter { current($0, in: stages)?.id == stage.id }
            return found.isEmpty ? nil : (stage, found)
        }
        var layout = Layout()
        layout.shown = stages.filter { $0.look == .show }.compactMap(here)
        layout.folded = stages.filter { $0.look == .fold }.compactMap(here)
        layout.hidden = stages.filter { $0.look == .hide }.compactMap(here)
        return layout
    }

    /// "2 hidden in 👎 Not again", "3 hidden in Not again and Didn't finish".
    static func hiddenLine(_ layout: Layout) -> String {
        let names = layout.hidden.map(\.stage.label)
        let joined = names.count > 1 ? names.dropLast().joined(separator: ", ") + " and " + names.last! : names.first ?? ""
        return "\(layout.hiddenCount) hidden in \(joined)"
    }

    /// Colors to pick from (the stage editor), as "RRGGBB".
    static let palette: [(hex: String, name: String)] = [
        ("7FA7D9", "Blue"), ("85C1A3", "Green"), ("E8A87C", "Orange"), ("B48AC4", "Purple"),
        ("E9A3A0", "Pink"), ("C9B26B", "Gold"), ("6FC3C9", "Teal"), ("8A8597", "Gray"),
    ]

    /// Emoji to pick from quickly; any other can be typed.
    static let emojis = ["👀", "🍳", "⭐", "❤️", "🔥", "🔁", "✅", "📖", "📍", "🎉", "🤔", "👎", "🚫", "💼", "🎁", "🏁"]

    /// "7FA7D9" → its number. Nil if it isn't six hex digits.
    static func hexValue(_ hex: String?) -> UInt32? {
        guard let hex, hex.count == 6 else { return nil }
        return UInt32(hex, radix: 16)
    }

    /// Its own color if it has one; else blue to start, orange along the way, green when
    /// finished, gray for the other endings.
    static func color(_ stage: ListStage, in stages: [ListStage]) -> Color {
        if let own = hexValue(stage.color) { return Color(hex: own) }
        if stage.finished {
            return stages.first(where: \.finished)?.id == stage.id ? Color(hex: 0x85C1A3) : Color(hex: 0x8A8597)
        }
        let going = stages.filter { !$0.finished }
        let at = going.firstIndex(of: stage) ?? 0
        return at == 0 ? Color(hex: 0x7FA7D9) : [Color(hex: 0xE8A87C), Color(hex: 0xB48AC4), Color(hex: 0xC9B26B)][(at - 1) % 3]
    }
}

/// Stage chips to pick one (55.5): in the add box, the editor and the card.
struct StagePicker: View {
    let stages: [ListStage]
    let picked: ListStage?
    let onPick: (ListStage) -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(stages) { stage in
                    let on = picked?.id == stage.id
                    let color = ListStages.color(stage, in: stages)
                    Button {
                        onPick(stage)
                        Haptics.tap()
                    } label: {
                        Text(stage.label)
                            .font(.caption.weight(.heavy))
                            .foregroundStyle(color)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(color.opacity(on ? 0.3 : 0.08), in: Capsule())
                            .overlay(Capsule().strokeBorder(color.opacity(on ? 0.9 : 0.3)))
                            .opacity(on ? 1 : 0.6)
                    }
                    .buttonStyle(.borderless)
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
        }
    }
}
