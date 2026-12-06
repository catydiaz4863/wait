import SwiftUI

// MARK: - Row behavior

/// Every item row works the same everywhere: tap to edit, swipe right for done,
/// swipe left for drop / tomorrow.
struct ItemRowActions: ViewModifier {
    let item: Item
    let store: ItemStore
    let onEdit: () -> Void
    @State private var moveAsk: MoveAgainAsk?

    func body(content: Content) -> some View {
        content
            .contentShape(Rectangle())
            .onTapGesture(perform: onEdit)
            .swipeActions(edge: .leading, allowsFullSwipe: true) {
                if item.status == .done {
                    Button {
                        store.reopen(item)
                    } label: {
                        Label("Undo", systemImage: "arrow.uturn.backward")
                    }
                    .tint(Theme.secondaryAction)
                } else {
                    Button {
                        ItemRowActions.complete(item, store: store)
                    } label: {
                        Label("Done", systemImage: "checkmark")
                    }
                    .tint(Theme.doneAction)
                }
            }
            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                if item.status != .done {
                    Button(role: .destructive) {
                        store.drop(item)
                    } label: {
                        Label("Drop", systemImage: "xmark")
                    }
                    .tint(Theme.dropAction)
                    Button {
                        let push = {
                            store.pushToTomorrow(store.items.first { $0.id == item.id } ?? item)
                            Haptics.light()
                        }
                        if let times = store.movesToAskAbout(item) {
                            moveAsk = MoveAgainAsk(item: item, times: times, move: push)
                        } else {
                            push()
                        }
                    } label: {
                        Label("Tomorrow", systemImage: "arrow.right")
                    }
                    .tint(Theme.secondaryAction)
                }
            }
            .listRowBackground(Theme.surface)
            .askBeforeMovingAgain($moveAsk, store: store)
    }

    static func complete(_ item: Item, store: ItemStore) {
        store.complete(item)
        Haptics.success()
    }

    static func toggleDone(_ item: Item, store: ItemStore) {
        if item.status == .done {
            store.reopen(item)
        } else {
            complete(item, store: store)
        }
    }
}

extension View {
    func itemRowActions(_ item: Item, store: ItemStore, onEdit: @escaping () -> Void) -> some View {
        modifier(ItemRowActions(item: item, store: store, onEdit: onEdit))
    }
}

// MARK: - Pieces

/// "DEC / 12" tile for plans.
struct DateTile: View {
    let date: Date

    var body: some View {
        VStack(spacing: 0) {
            Text(date.formatted(.dateTime.month(.abbreviated)).uppercased())
                .font(.caption2.weight(.semibold))
                .foregroundStyle(Theme.primary)
            Text(date.formatted(.dateTime.day(.twoDigits)))
                .font(.title2.weight(.bold))
                .monospacedDigit()
                .foregroundStyle(Theme.text)
        }
        .frame(width: 52, height: 56)
        .background(Theme.surfaceSecondary, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.outline))
        .accessibilityElement(children: .combine)
    }
}

/// A small status label: "Waiting", "Owed", "Maybe".
struct Pill: View {
    let text: String
    var strong = false
    /// A "Maybe" plan: the tentative color with a dashed edge, so it reads without color too.
    var tentative = false

    var body: some View {
        Text(text)
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(tentative ? Theme.surface : strong ? Theme.primarySoft : Theme.surfaceSecondary, in: Capsule())
            .foregroundStyle(tentative ? Theme.tentative : strong ? Theme.primary : Theme.secondaryText)
            .overlay {
                if tentative {
                    Capsule().strokeBorder(Theme.tentative, style: StrokeStyle(lineWidth: 1, dash: [3, 2]))
                } else {
                    Capsule().strokeBorder(Theme.outline)
                }
            }
    }
}

/// Bold section title in the home screen's style.
struct SectionTitle: View {
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(.title3.weight(.bold))
            .foregroundStyle(Theme.text)
            .textCase(nil)
            .padding(.leading, -4)
    }
}

/// "3 done today · 9 this week ✨"
enum DoneLabel {
    static func text(today count: Int, week: Int) -> String {
        let today = count == 1 ? "1 done today" : "\(count) done today"
        return week > count ? "\(today) · \(week) this week ✨" : "\(today) ✨"
    }
}
