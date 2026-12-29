import SwiftUI

/// Linked in a reply: what the chat linked or took off, and "For Mom's birthday brunch?"
/// with Yes and No for something that looks like it goes with a plan.
struct ReplyLinks: View {
    let result: CaptureResult
    let undone: Bool

    @Environment(ItemStore.self) private var store
    /// What I said to each ask ("linked" or "no").
    @State private var answered: [String: Bool] = [:]

    private func line(_ change: LinkChange) -> String? {
        CaptureMapper.linkLine(change, items: store.items + result.created, lists: store.lists,
                               entries: store.entries, habits: store.habits)
    }

    private func name(_ end: ThingLink.End) -> String? {
        CaptureMapper.linkName(end, items: store.items + result.created, lists: store.lists,
                               entries: store.entries, habits: store.habits)
    }

    var body: some View {
        let lines = result.linkChanges.compactMap(line)
        if !lines.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(lines, id: \.self) { Text($0) }
            }
            .font(.footnote)
            .foregroundStyle(Theme.secondaryText)
            .fixedSize(horizontal: false, vertical: true)
            .strikethrough(undone)
        }
        if !undone {
            ForEach(result.linkAsks) { ask in
                askView(ask)
            }
        }
    }

    @ViewBuilder
    private func askView(_ ask: LinkAsk) -> some View {
        if let other = name(ask.other), name(ask.thing) != nil {
            VStack(alignment: .leading, spacing: 8) {
                if let yes = answered[ask.id] {
                    Text(yes ? "🔗 Linked to \(other)." : "OK, I won't ask about that again.")
                        .font(.footnote)
                        .foregroundStyle(Theme.secondaryText)
                } else {
                    Text("For \(other)?")
                        .font(.subheadline.weight(.semibold))
                    HStack(spacing: 8) {
                        Button("Yes, link it") {
                            store.link(ask.thing, with: ask.other)
                            answered[ask.id] = true
                            Haptics.success()
                        }
                        .buttonStyle(.borderedProminent)
                        Button("No") {
                            LinkDeclines.add(ask.thing, ask.other)
                            answered[ask.id] = false
                            Haptics.light()
                        }
                        .buttonStyle(.bordered)
                    }
                    .font(.subheadline.weight(.semibold))
                    .buttonBorderShape(.capsule)
                    .tint(Theme.primary)
                }
            }
        }
    }
}
