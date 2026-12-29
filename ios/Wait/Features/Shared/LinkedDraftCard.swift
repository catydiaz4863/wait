import SwiftUI

/// Linked on a create or edit screen: the same look as the Linked card, but nothing is
/// saved until Save. Cancel, or backing out of something new, leaves no links behind.
struct LinkedDraftCard: View {
    /// The thing being made or edited. Something new already has its id here.
    let screen: ThingLink.End
    @Binding var draft: LinkDraft
    /// A plan or to-do as it is on screen so far (its kind and day decide how links go).
    var item: Item?
    /// The name typed so far, for "Link to …".
    var name: String?

    @Environment(ItemStore.self) private var store
    @State private var picking = false

    /// Already saved as linked (nothing for something new). A place picked from a list
    /// shows in Location, so it stays out of here.
    private var saved: [ThingLink.End] {
        Links.ends(linkedTo: screen, in: store.links).filter { $0.kind != .entry }
    }

    private var shownEnds: [ThingLink.End] { draft.ends(saved: saved) }

    private var things: [Links.Thing] {
        Links.sorted(Links.resolve(shownEnds, items: store.items, lists: store.lists,
                                          entries: store.entries, habits: store.habits))
    }

    var body: some View {
        let things = self.things
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Linked")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.secondaryText)
                Spacer()
                Button {
                    picking = true
                } label: {
                    Label("Link", systemImage: "plus")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.primary)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Link something")
            }
            if things.isEmpty && draft.newTodos.isEmpty {
                Text(emptyText)
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            ForEach(Array(draft.newTodos.enumerated()), id: \.offset) { index, title in
                row(icon: AnyView(LinkedIcon(thing: .item(Item(title: title)))), title: title,
                    detail: "To-do · added when you save") {
                    draft.removeTodo(at: index)
                }
            }
            ForEach(things) { thing in
                row(icon: AnyView(LinkedIcon(thing: thing)), title: thing.title,
                    detail: Links.detail(thing, entries: store.entries, now: Date(), calendar: .current)) {
                    draft.remove(thing.end)
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .sheet(isPresented: $picking) {
            LinkPickerSheet(
                screen: screen, draft: item, draftName: name, taken: shownEnds,
                onPick: { end, movingBefore in draft.add(end, movingBefore: movingBefore) },
                onAddTodo: { title in draft.addTodo(title) })
                .environment(store)
        }
    }

    private func row(icon: AnyView, title: String, detail: String, remove: @escaping () -> Void) -> some View {
        HStack(spacing: 12) {
            icon
            VStack(alignment: .leading, spacing: 2) {
                Text(title).foregroundStyle(Theme.text).lineLimit(2)
                Text(detail)
                    .font(.footnote)
                    .foregroundStyle(Theme.secondaryText)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            Button {
                withAnimation { remove() }
                Haptics.light()
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.title3)
                    .foregroundStyle(Theme.secondaryText)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Remove \(title) from here")
        }
    }

    private var emptyText: String {
        switch screen.kind {
        case .item: return "To-dos, lists, a habit: anything that goes with this."
        case .list: return "Plans and habits this list goes with."
        case .entry: return "Plans that picked this one."
        case .habit: return "Plans and lists that go with this habit."
        }
    }
}
