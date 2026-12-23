import SwiftUI

/// Where the chat was opened from. wait. uses it as a hint: "eggs" said on Groceries goes
/// on Groceries, "did yoga" said on Habits checks off yoga.
enum ChatScreen: Equatable {
    case home, calendar, lists, habits
    case list(id: String, name: String)
    /// A thing on a list, open when the chat was asked for (61): "it" and photos fill it.
    case entry(id: String, listId: String, name: String, listName: String)

    /// The pill at the top of the chat (61.3): "Caldo de res · Recipes". Nil: no pill.
    var pill: String? {
        switch self {
        case .list(_, let name): return name
        case .entry(_, _, let name, let listName): return "\(name) · \(listName)"
        default: return nil
        }
    }

    var listId: String? {
        switch self {
        case .list(let id, _): return id
        case .entry(_, let listId, _, _): return listId
        default: return nil
        }
    }

    /// What the backend gets: the kind, and for a list its ref in this message ("l2").
    func wire(lists: ListContext) -> CaptureService.ScreenWire? {
        switch self {
        case .home: return nil
        case .calendar: return .init(kind: "calendar", list: nil)
        case .lists: return .init(kind: "lists", list: nil)
        case .habits: return .init(kind: "habits", list: nil)
        case .list(let id, _):
            guard let ref = lists.lists.first(where: { $0.value.id == id })?.key else { return nil }
            return .init(kind: "list", list: ref)
        case .entry(let id, let listId, _, _):
            guard let ref = lists.lists.first(where: { $0.value.id == listId })?.key else { return nil }
            guard let open = lists.entries.first(where: { $0.value.id == id }) else {
                return .init(kind: "list", list: ref)
            }
            // Only this one recipe's words go along (62.4); others stay "13 ingredients".
            let ingredients = open.value.ingredients ?? [], steps = open.value.steps ?? []
            return .init(kind: "list", list: ref, entry: open.key,
                         ingredients: ingredients.isEmpty ? nil : Array(ingredients.prefix(60)),
                         steps: steps.isEmpty ? nil : Array(steps.prefix(40)))
        }
    }
}

/// The round wait. button in the middle of the tab bar. Tap: the chat (type, talk or
/// share a photo). Hold: talk; a bubble shows the words as they come, and letting go
/// opens the chat with them. Both open half-height over the screen (RootView shows it).
struct WaitButton: View {
    let screen: ChatScreen

    @State private var talk = HoldToTalk.shared
    @State private var pressedAt: Date?
    @State private var holding = false
    /// Finger down: the button reacts right away, before it knows tap or hold.
    @State private var pressed = false

    /// How long a press counts as a tap.
    private let holdAfter: Duration = .milliseconds(180)

    var body: some View {
        ZStack {
            Circle()
                .fill(Theme.primary)
                .frame(width: 56, height: 56)
                .shadow(color: .black.opacity(0.18), radius: 6, y: 2)
                .scaleEffect(holding ? 1.12 : (pressed ? 0.92 : 1))
            Image(systemName: "waveform")
                .font(.title2.weight(.semibold))
                .foregroundStyle(Theme.onPrimary)
                .symbolEffect(.variableColor.iterative, isActive: holding)
        }
        .animation(.spring(duration: 0.25), value: holding)
        .animation(.spring(duration: 0.15), value: pressed)
        .overlay(alignment: .bottom) {
            if holding {
                bubble
                    .offset(y: -76)
                    .transition(.scale(scale: 0.8, anchor: .bottom).combined(with: .opacity))
            }
        }
        .contentShape(Circle())
        .gesture(press)
        .accessibilityElement()
        .accessibilityLabel("wait.")
        .accessibilityHint("Opens the chat. Hold to talk.")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { open(.typing) }
        .onAppear { talk.prepare() }
    }

    /// Down: wait a beat; still down then, start listening. Up: a tap, or done talking.
    private var press: some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { _ in
                guard pressedAt == nil else { return }
                let now = Date()
                pressedAt = now
                pressed = true
                Haptics.press()
                Task {
                    try? await Task.sleep(for: holdAfter)
                    guard pressedAt == now else { return }
                    holding = true  // the bubble shows straight away
                    let started = await talk.start()
                    guard pressedAt == now else {
                        talk.cancel()  // let go while it was starting
                        return
                    }
                    if started {
                        Haptics.start()  // listening now
                        HoldHint.noteUsed()
                    } else {
                        holding = false
                        pressed = false
                        pressedAt = nil
                        open(.voice)  // the chat explains what's missing (mic permission)
                    }
                }
            }
            .onEnded { _ in
                defer {
                    pressedAt = nil
                    pressed = false
                }
                guard holding else {
                    open(.typing)
                    return
                }
                holding = false
                let said = talk.preview
                if let file = talk.stop() {
                    Haptics.light()
                    open(.recorded(file, preview: said))
                } else {
                    talk.cancel()
                }
            }
    }

    /// "Listening…", then the words as they come.
    private var bubble: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 3) {
                ForEach(0..<5) { bar in
                    Capsule()
                        .fill(Theme.primary)
                        .frame(width: 3, height: 6 + CGFloat(talk.level) * CGFloat([10, 16, 20, 16, 10][bar]))
                }
            }
            .frame(height: 26)
            .animation(.easeOut(duration: 0.1), value: talk.level)
            Text(talk.preview.isEmpty ? "Listening… let go when you're done" : talk.preview)
                .font(.subheadline)
                .foregroundStyle(talk.preview.isEmpty ? Theme.secondaryText : Theme.text)
                .lineLimit(4)
                .truncationMode(.head)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .frame(width: 280, alignment: .leading)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Theme.border))
        .shadow(color: .black.opacity(0.2), radius: 12, y: 4)
        .allowsHitTesting(false)
    }

    private func open(_ start: CaptureView.Start) {
        AppRouter.shared.capture = CaptureRequest(start: start, screen: screen)
    }
}
