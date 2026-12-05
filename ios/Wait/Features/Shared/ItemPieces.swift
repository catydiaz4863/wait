import SwiftUI

// MARK: - Row behavior

/// Every item row works the same everywhere: tap to edit, swipe right for done,
/// swipe left for drop / tomorrow.
struct ItemRowActions: ViewModifier {
    let item: Item
    let store: ItemStore
    let onEdit: () -> Void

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
                    .tint(Theme.accent)
                }
            }
            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                if item.status != .done {
                    Button(role: .destructive) {
                        store.drop(item)
                    } label: {
                        Label("Drop", systemImage: "xmark")
                    }
                    Button {
                        store.pushToTomorrow(item)
                        Haptics.light()
                    } label: {
                        Label("Tomorrow", systemImage: "arrow.right")
                    }
                    .tint(Theme.secondaryAction)
                }
            }
            .listRowBackground(Theme.surface)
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
                .foregroundStyle(Theme.accent)
            Text(date.formatted(.dateTime.day(.twoDigits)))
                .font(.title2.weight(.bold))
                .monospacedDigit()
                .foregroundStyle(Theme.text)
        }
        .frame(width: 52, height: 56)
        .background(Theme.chip, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

/// A small status label: "Waiting", "Owed".
struct Pill: View {
    let text: String
    var strong = false

    var body: some View {
        Text(text)
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(strong ? Theme.brandSurface : Theme.chip, in: Capsule())
            .foregroundStyle(strong ? Theme.accent : Theme.secondaryText)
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
