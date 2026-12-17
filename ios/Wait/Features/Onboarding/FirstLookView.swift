import SwiftUI

/// A few quick pointers over the real app, once, right after setup. Each one switches to
/// the tab it talks about and spotlights the real thing; one short line each.
struct FirstLookView: View {
    /// "3": the tour that walks the tabs, shown once more to everyone.
    static let seenKey = "firstLookSeen3"

    @Binding var tab: RootView.Tab
    @AppStorage(FirstLookView.seenKey) private var seen = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var step = 0
    @State private var pulse = false
    private let targets = TourFrames.shared

    private struct Pointer {
        let tab: RootView.Tab
        /// What to spotlight; nil points at the tab itself.
        let target: TourTarget?
        let title: String
        let text: String
    }

    private let pointers = [
        Pointer(tab: .home, target: .waitButton, title: "Talk to wait. here", text: "Tap to type. Hold to talk."),
        Pointer(tab: .home, target: .topCard, title: "What's next is on top", text: "Tap it for Done or Tomorrow."),
        Pointer(tab: .calendar, target: .calendarHeader, title: "Your week, at a glance", text: "Pinch to fit the whole day."),
        Pointer(tab: .lists, target: nil, title: "Lists for everything", text: "Groceries pop up at the store."),
        Pointer(tab: .habits, target: nil, title: "Habits, by the week", text: "No streaks to lose."),
        Pointer(tab: .home, target: .you, title: "You & Settings", text: "Friends, your code, and Settings behind the gear."),
    ]

    var body: some View {
        GeometryReader { proxy in
            let origin = proxy.frame(in: .global).origin
            let size = proxy.size
            let pointer = pointers[step]
            let spot = spotlight(for: pointer, origin: origin, size: size)

            ZStack {
                // Dim everything but the spotlight.
                ZStack {
                    Color.black.opacity(0.55)
                    if let spot {
                        RoundedRectangle(cornerRadius: spot.radius, style: .continuous)
                            .frame(width: spot.rect.width, height: spot.rect.height)
                            .position(x: spot.rect.midX, y: spot.rect.midY)
                            .blendMode(.destinationOut)
                    }
                }
                .compositingGroup()

                if let spot {
                    RoundedRectangle(cornerRadius: spot.radius, style: .continuous)
                        .strokeBorder(.white, lineWidth: 3)
                        .frame(width: spot.rect.width, height: spot.rect.height)
                        .scaleEffect(pulse && !reduceMotion ? 1.06 : 1)
                        .opacity(pulse && !reduceMotion ? 0.5 : 1)
                        .position(x: spot.rect.midX, y: spot.rect.midY)
                        .allowsHitTesting(false)
                }

                card(pointer, spot: spot, size: size)
                    .id(step)
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
            }
        }
        .ignoresSafeArea()
        .contentShape(Rectangle())
        .onTapGesture(perform: next)
        .animation(.easeInOut(duration: 0.25), value: step)
        .onAppear {
            tab = pointers[0].tab
            withAnimation(.easeInOut(duration: 1).repeatForever(autoreverses: true)) { pulse = true }
        }
        .accessibilityAddTraits(.isModal)
    }

    private struct Spot {
        let rect: CGRect
        let radius: CGFloat
        /// Pointing at the tab bar (Lists, Habits): the card sits just above it.
        let isTab: Bool
    }

    private func spotlight(for pointer: Pointer, origin: CGPoint, size: CGSize) -> Spot? {
        if let target = pointer.target {
            guard let frame = targets.frames[target], frame.width > 0 else { return nil }
            let rect = frame.offsetBy(dx: -origin.x, dy: -origin.y).insetBy(dx: -8, dy: -8)
            let round = target == .waitButton || target == .you
            return Spot(rect: rect, radius: round ? rect.height / 2 : 22, isTab: false)
        }
        // A tab: its spot in the tab bar (five slots, the wait. button in the middle).
        let slot: CGFloat = switch pointer.tab {
        case .home: 0
        case .calendar: 1
        case .wait: 2
        case .lists: 3
        case .habits: 4
        }
        // The floating dock is narrower than the screen and its tabs sit a bit below the
        // wait. button's middle (measured on an iPhone): spaced evenly around the center.
        let button = (targets.frames[.waitButton]?.midY ?? (size.height - 76)) - origin.y
        let spacing = (size.width - 72) / 5
        let center = CGPoint(x: size.width / 2 + (slot - 2) * spacing, y: button + 20)
        let rect = CGRect(x: center.x - 40, y: center.y - 32, width: 80, height: 64)
        return Spot(rect: rect, radius: 26, isTab: true)
    }

    private func card(_ pointer: Pointer, spot: Spot?, size: CGSize) -> some View {
        // Below the spotlight when it's in the top half, else above it.
        let above = spot.map { $0.rect.midY > size.height / 2 } ?? true
        return VStack(spacing: 0) {
            if !above, let spot { Color.clear.frame(height: spot.rect.maxY + 16) }
            if above { Spacer(minLength: 0) }
            content(pointer)
            if !above { Spacer(minLength: 0) }
            if above { Color.clear.frame(height: spot.map { size.height - $0.rect.minY + 16 } ?? 140) }
        }
        .padding(.horizontal, 24)
    }

    private func content(_ pointer: Pointer) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(pointer.title)
                .font(.title3.weight(.bold))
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
                    Button("Skip") { finish() }
                        .font(.subheadline)
                        .foregroundStyle(Theme.secondaryText)
                        .frame(minHeight: 44)
                }
                Button(action: next) {
                    Text(step < pointers.count - 1 ? "Next" : "Got it")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(Theme.onPrimary)
                        .padding(.horizontal, 18)
                        .frame(minHeight: 40)
                        .background(Theme.primary, in: Capsule())
                }
                .buttonStyle(.plain)
                .padding(.leading, 6)
            }
        }
        .padding(18)
        .frame(maxWidth: 340, alignment: .leading)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .shadow(color: .black.opacity(0.25), radius: 14, y: 6)
    }

    private func next() {
        if step < pointers.count - 1 {
            step += 1
            tab = pointers[step].tab
        } else {
            finish()
        }
    }

    private func finish() {
        tab = .home
        seen = true
    }
}
