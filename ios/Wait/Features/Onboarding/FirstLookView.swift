import SwiftUI

/// Four quick pointers over the real Home screen, once, right after setup (and once for
/// people who set up before it existed). Tap anywhere for the next one.
struct FirstLookView: View {
    static let seenKey = "firstLookSeen"

    @AppStorage(FirstLookView.seenKey) private var seen = false
    @State private var step = 0

    private struct Pointer {
        let title: String
        let text: String
        /// Where on screen the thing it points at is.
        let alignment: Alignment
        /// How far from that edge the card sits, to land next to the thing.
        let inset: CGFloat
        let arrow: String
    }

    private let pointers = [
        Pointer(title: "Talk to wait. here",
                text: "Tap to type, talk or snap a photo. Hold it and just talk. Plans, to-dos, groceries, anything. This is the main thing.",
                alignment: .bottom, inset: 80, arrow: "arrow.down"),
        Pointer(title: "Your day",
                text: "What's on today. Tap something for Done, Tomorrow or Drop it, so nothing piles up.",
                alignment: .top, inset: 150, arrow: "arrow.up"),
        Pointer(title: "Calendar, Lists, Habits",
                text: "Your week, your lists (groceries, restaurants, gifts), and the things you want to do more.",
                alignment: .bottom, inset: 80, arrow: "arrow.down"),
        Pointer(title: "You",
                text: "The person icon up top: what wait. knows about you, how you plan, wake-ups. Change anything, any time.",
                alignment: .topTrailing, inset: 56, arrow: "arrow.up.right"),
    ]

    var body: some View {
        let pointer = pointers[step]
        ZStack(alignment: pointer.alignment) {
            Color.black.opacity(0.45)
                .ignoresSafeArea()

            card(pointer)
                .padding(pointer.alignment == .bottom ? .bottom : .top, pointer.inset)
                .padding(.horizontal, 20)
                .id(step)
                .transition(.opacity.combined(with: .scale(scale: 0.96)))
        }
        .contentShape(Rectangle())
        .onTapGesture(perform: next)
        .animation(.easeInOut(duration: 0.2), value: step)
        .accessibilityAddTraits(.isModal)
    }

    private func card(_ pointer: Pointer) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if pointer.alignment != .bottom { arrow(pointer) }
            Text(pointer.title)
                .font(.headline)
                .foregroundStyle(Theme.text)
            Text(pointer.text)
                .font(.subheadline)
                .foregroundStyle(Theme.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Text("\(step + 1) of \(pointers.count)")
                    .font(.caption)
                    .foregroundStyle(Theme.secondaryText)
                Spacer()
                if step < pointers.count - 1 {
                    Button("Skip") { seen = true }
                        .font(.subheadline)
                        .foregroundStyle(Theme.secondaryText)
                }
                Button(step < pointers.count - 1 ? "Next" : "Got it", action: next)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.primary)
                    .padding(.leading, 8)
            }
            if pointer.alignment == .bottom { arrow(pointer) }
        }
        .padding(16)
        .frame(maxWidth: 340, alignment: .leading)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .shadow(color: .black.opacity(0.2), radius: 12, y: 4)
    }

    private func arrow(_ pointer: Pointer) -> some View {
        Image(systemName: pointer.arrow)
            .font(.title3.weight(.semibold))
            .foregroundStyle(Theme.primary)
            .frame(maxWidth: .infinity, alignment: pointer.alignment == .topTrailing ? .trailing : .center)
    }

    private func next() {
        if step < pointers.count - 1 {
            step += 1
        } else {
            seen = true
        }
    }
}
