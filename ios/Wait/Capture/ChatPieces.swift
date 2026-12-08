import SwiftUI

// Pieces the chat shares with the debrief and other screens: the bubble, the
// recording bar, heads-up lines and the sheet a list or habit card opens.

/// wait.'s: on the left, on a card.
struct WaitBubble<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        HStack {
            content
                .foregroundStyle(Theme.text)
                .padding(14)
                .background(Theme.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(Theme.border))
            Spacer(minLength: 32)
        }
    }
}

/// While I'm talking: cancel, my level, the time, and send.
struct RecordingBar: View {
    let level: Float
    let elapsed: TimeInterval
    let cancel: () -> Void
    let stop: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Button(action: cancel) {
                Image(systemName: "xmark")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Theme.secondaryText)
                    .frame(width: 40, height: 40)
                    .background(Theme.surfaceSecondary, in: Circle())
            }
            .accessibilityLabel("Cancel recording")

            LevelMeter(level: level)
                .frame(height: 36)

            Text(clock)
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(Theme.text)

            Button(action: stop) {
                Image(systemName: "arrow.up")
                    .font(.body.weight(.bold))
                    .foregroundStyle(Theme.onPrimary)
                    .frame(width: 44, height: 44)
                    .background(Theme.primary, in: Circle())
            }
            .accessibilityLabel("Done talking, send")
        }
        .padding(.vertical, 2)
    }

    private var clock: String {
        let whole = Int(elapsed)
        return String(format: "%d:%02d", whole / 60, whole % 60)
    }
}

/// A row of bars that move with my voice, so I can see it's listening.
private struct LevelMeter: View {
    let level: Float
    private static let bars = 22

    var body: some View {
        HStack(alignment: .center, spacing: 3) {
            ForEach(0..<Self.bars, id: \.self) { index in
                Capsule()
                    .fill(Theme.primary)
                    .frame(width: 4, height: height(for: index))
            }
        }
        .frame(maxWidth: .infinity)
        .animation(.easeOut(duration: 0.12), value: level)
        .accessibilityHidden(true)
    }

    /// Taller in the middle, scaled by how loud I am.
    private func height(for index: Int) -> CGFloat {
        let middle = Double(Self.bars - 1) / 2
        let shape = 1 - abs(Double(index) - middle) / middle * 0.6
        let wobble = 0.75 + 0.25 * sin(Double(index) * 1.7)
        return max(4, 36 * CGFloat(Double(level) * shape * wobble))
    }
}

/// "Heads up" lines (RealityCheck): facts about what I just added, never a block.
struct HeadsUp: View {
    let notes: [RealityCheck.Note]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Heads up")
                .font(.caption.weight(.bold))
                .foregroundStyle(Theme.warning)
            ForEach(notes) { note in
                Label {
                    Text(note.text)
                        .fixedSize(horizontal: false, vertical: true)
                } icon: {
                    Image(systemName: note.systemImage)
                        .foregroundStyle(Theme.warning)
                }
                .font(.footnote)
                .foregroundStyle(Theme.text)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// The list or habit a chat card opens.
struct ChatLinkSheet: View {
    let link: ChatLink
    let close: () -> Void

    var body: some View {
        switch link {
        case .list(let id):
            NavigationStack {
                ListDetailView(listId: id)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Done", action: close)
                        }
                    }
            }
            .tint(Theme.primary)
        case .habit(let id):
            HabitSheet(habitId: id)
        }
    }
}

/// Something a chat card opens.
enum ChatLink: Identifiable {
    case list(String)
    case habit(String)

    var id: String {
        switch self {
        case .list(let id): return "list-\(id)"
        case .habit(let id): return "habit-\(id)"
        }
    }
}
