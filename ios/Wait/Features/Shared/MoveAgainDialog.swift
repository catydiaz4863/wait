import SwiftUI

/// A move waiting on my answer: "You've moved it 3 times. Move it, drop it, or leave it?"
struct MoveAgainAsk: Identifiable {
    let id = UUID()
    let item: Item
    let times: Int
    /// Does the move I asked for.
    let move: () -> Void
}

extension View {
    /// Asks before I move something I've already moved a few times (see
    /// ItemStore.movesToAskAbout). Moving again is always allowed; I can also
    /// drop it, leave it, or turn the question off.
    func askBeforeMovingAgain(_ ask: Binding<MoveAgainAsk?>, store: ItemStore,
                              onDrop: (() -> Void)? = nil) -> some View {
        confirmationDialog(
            ask.wrappedValue.map { "You've moved \u{201C}\($0.item.title)\u{201D} \($0.times) times" } ?? "",
            isPresented: Binding(get: { ask.wrappedValue != nil }, set: { if !$0 { ask.wrappedValue = nil } }),
            titleVisibility: .visible,
            presenting: ask.wrappedValue
        ) { pending in
            Button("Move it") { pending.move() }
            Button("Drop it", role: .destructive) {
                store.drop(store.items.first { $0.id == pending.item.id } ?? pending.item)
                Haptics.light()
                onDrop?()
            }
            Button("Move it, and stop asking") {
                ItemStore.asksBeforeMovingAgain = false
                pending.move()
            }
            Button("Leave it", role: .cancel) {}
        } message: { _ in
            Text("Totally fine to move it again. Or let it go if it's not happening.")
        }
    }
}
