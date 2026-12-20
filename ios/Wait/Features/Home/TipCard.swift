import SwiftUI

/// One tip on Home, right when it helps: Show me, Not now, or ✕. Any answer and it's gone for good.
struct TipCard: View {
    let tip: HomeTip
    let onYes: () -> Void
    let onNo: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "lightbulb")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.primary)
                    .frame(width: 32, height: 32)
                    .background(Theme.primary.opacity(0.12), in: Circle())
                VStack(alignment: .leading, spacing: 3) {
                    Text("TIP")
                        .font(.caption.weight(.bold))
                        .tracking(0.5)
                        .foregroundStyle(Theme.primary)
                    Text(tip.title)
                        .font(.body.weight(.semibold))
                    Text(tip.body)
                        .font(.subheadline)
                        .foregroundStyle(Theme.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                Button(action: onNo) {
                    Image(systemName: "xmark")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Theme.secondaryText)
                        .padding(6)
                }
                .accessibilityLabel("Close tip")
            }
            HStack(spacing: 20) {
                Button(action: onYes) {
                    Text(tip.yes)
                        .font(.subheadline.weight(.semibold))
                        .padding(.vertical, 6)
                        .foregroundStyle(Theme.primary)
                }
                if tip.action != .none {
                    Button(action: onNo) {
                        Text("Not now")
                            .font(.subheadline.weight(.semibold))
                            .padding(.vertical, 6)
                            .foregroundStyle(Theme.secondaryText)
                    }
                }
            }
        }
        .buttonStyle(.plain)
        .padding(.vertical, 4)
    }
}

/// Opening what a tip points at, from Home or from Settings → Help.
@MainActor
enum TipOpener {
    static func chat(_ chat: TipAction.Chat) {
        switch chat {
        case .voice: AppRouter.shared.capture = CaptureRequest(start: .voice)
        case .text(let text): AppRouter.shared.capture = CaptureRequest(start: .prefilled(text))
        }
    }

    static func photos() {
        AppRouter.shared.capture = CaptureRequest(start: .photos)
    }

    /// The Calendar tab, with See with… open.
    static func seeWith() {
        AppRouter.shared.seeWithTap = UUID()
    }

    /// The Add form, set to 🎊 Occasion.
    static func occasion() {
        AppRouter.shared.addTap = AppRouter.AddTap(screen: .home, kind: .occasion)
    }

    /// The usual wake-up (an hour before), then the sheet to change it.
    static func wakeUp(itemId: String, store: ItemStore) {
        guard let item = store.items.first(where: { $0.id == itemId }) else { return }
        Task {
            if await WakeUpCenter.shared.set(for: item) {
                NotificationScheduler.shared.reschedule(items: store.items)
                AppRouter.shared.wakeSetupItemId = itemId
            }
        }
    }
}
