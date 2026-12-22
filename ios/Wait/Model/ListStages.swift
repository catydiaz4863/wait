import SwiftUI

/// One stage (55): "Want to read", "Reading", "Read 🏁". Finished ones count as done, so
/// they fold to the bottom and, on a list that doesn't keep what's done, leave the next day.
struct ListStage: Codable, Equatable, Hashable, Identifiable {
    var id: String = UUID().uuidString
    var name: String
    var finished = false

    init(id: String = UUID().uuidString, name: String, finished: Bool = false) {
        self.id = id
        self.name = name
        self.finished = finished
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        name = (try? c.decodeIfPresent(String.self, forKey: .name)) ?? ""
        finished = (try? c.decodeIfPresent(Bool.self, forKey: .finished)) ?? false
    }
}

/// A ready set (55.1): only a starting point, every name can change.
struct StageSet: Identifiable, Equatable {
    let name: String
    let emoji: String
    let stages: [ListStage]
    var id: String { name }

    private static func set(_ name: String, _ emoji: String, _ going: [String], _ finished: [String]) -> StageSet {
        StageSet(name: name, emoji: emoji,
                 stages: going.map { ListStage(name: $0) } + finished.map { ListStage(name: $0, finished: true) })
    }

    static let ready: [StageSet] = [
        set("Simple", "✅", ["To do", "Doing"], ["Done", "Didn't do"]),
        set("Reading", "📚", ["Want to read", "Reading"], ["Read", "Didn't finish"]),
        set("Watching", "🎬", ["Want to watch", "Watching"], ["Watched"]),
        set("Job hunt", "💼", ["Applied", "Interview"], ["Offer", "Didn't get it"]),
        set("Gifts", "🎁", ["Idea", "Bought", "Wrapped"], ["Given"]),
    ]

    /// ＋ Make your own stages: a start to rename.
    static var own: [ListStage] { [ListStage(name: "To do"), ListStage(name: "Done", finished: true)] }

    /// The same set again with fresh ids, so two lists never share stage ids.
    func fresh() -> [ListStage] { stages.map { ListStage(name: $0.name, finished: $0.finished) } }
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

    /// The list's sections (55.3): the furthest-along stages first, finished ones last.
    static func sections(_ entries: [ListEntry], stages: [ListStage]) -> [(stage: ListStage, entries: [ListEntry])] {
        let going = stages.filter { !$0.finished }.reversed()
        let finished = stages.filter(\.finished)
        return (Array(going) + finished).compactMap { stage in
            let here = entries.filter { current($0, in: stages)?.id == stage.id }
            return here.isEmpty ? nil : (stage, here)
        }
    }

    /// "Read 12 · Didn't finish 2".
    static func finishedCounts(_ entries: [ListEntry], stages: [ListStage]) -> String {
        stages.filter(\.finished).compactMap { stage in
            let n = entries.filter { current($0, in: stages)?.id == stage.id }.count
            return n == 0 ? nil : "\(stage.name) \(n)"
        }.joined(separator: " · ")
    }

    /// Blue to start, orange along the way, green when finished, gray for the other endings.
    static func color(_ stage: ListStage, in stages: [ListStage]) -> Color {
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
                        Text(stage.finished ? "🏁 \(stage.name)" : stage.name)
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
