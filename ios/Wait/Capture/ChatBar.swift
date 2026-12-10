import SwiftUI

/// Where the chat was opened from. wait. uses it as a hint: "eggs" said on Groceries goes
/// on Groceries, "did yoga" said on Habits checks off yoga.
enum ChatScreen: Equatable {
    case home, calendar, lists, habits
    case list(id: String, name: String)

    var placeholder: String {
        switch self {
        case .home: "Tell me or ask me anything…"
        case .calendar: "Plan something or ask about your week…"
        case .lists: "Add to a list or ask…"
        case .habits: "Log a habit or ask…"
        case .list(_, let name): "Add to \(name) or ask…"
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
        }
    }
}

/// "Tell me or ask me anything", with photo and voice, at the bottom of every tab and list.
/// Opens the chat half-height over the screen (AppRouter.capture; RootView shows it).
struct ChatBar: View {
    let screen: ChatScreen

    var body: some View {
        HStack(spacing: 8) {
            Button {
                open(.typing)
            } label: {
                HStack {
                    Text(screen.placeholder)
                        .foregroundStyle(Theme.secondaryText)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 16)
                .frame(height: 46)
                .background(Theme.surface, in: Capsule())
                .overlay(Capsule().stroke(Theme.inputBorder))
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Type something to add, change or ask")

            Button {
                open(.photos)
            } label: {
                Image(systemName: "photo")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(Theme.primary)
                    .frame(width: 46, height: 46)
                    .background(Theme.surfaceSecondary, in: Circle())
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Add from a photo or screenshot")

            Button {
                open(.voice)
            } label: {
                Image(systemName: "mic.fill")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(Theme.onPrimary)
                    .frame(width: 46, height: 46)
                    .background(Theme.primary, in: Circle())
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Say something to add, change or ask")
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 8)
        .background(.bar)
    }

    private func open(_ start: CaptureView.Start) {
        AppRouter.shared.capture = CaptureRequest(start: start, screen: screen)
    }
}
