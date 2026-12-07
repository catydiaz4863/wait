import SwiftUI

struct ItemRowView: View {
    let item: Item
    let now: Date
    let showsDay: Bool
    /// Lines from my lists ("🛒 While you're there: conditioner").
    var links: [String] = []
    let onToggleDone: () -> Void

    private var isDone: Bool { item.status == .done }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Button(action: onToggleDone) {
                Image(systemName: isDone ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(isDone ? Theme.primary : item.importance == .must ? Theme.urgent : Theme.icon)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(isDone ? "Mark as not done" : "Mark as done")

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(item.title)
                        .strikethrough(isDone)
                        .foregroundStyle(isDone ? Theme.secondaryText : Theme.text)
                    if item.firmness == .locked {
                        Image(systemName: "lock.fill")
                            .font(.caption)
                            .foregroundStyle(Theme.urgent)
                            .accessibilityLabel("Can't miss")
                    }
                    RepeatMark(item: item)
                    AreaMark(item: item)
                }
                DueTag(item: item, now: now)
                if let meta = ItemFormat.meta(for: item, now: now, showsDay: showsDay) {
                    Text(meta)
                        .font(.caption)
                        .foregroundStyle(Theme.secondaryText)
                }
                if !isDone { LinkLines(lines: links) }
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 2)
    }
}
