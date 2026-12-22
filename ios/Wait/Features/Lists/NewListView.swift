import SwiftUI

/// ＋ on Lists (52 A): one screen. Name it, tap what each thing has (or nothing: a plain
/// list), or start from a shortcut that taps a few chips for you. Nothing is locked.
struct NewListView: View {
    /// The list made, and whether to share it next.
    let onCreate: (ItemList, Bool) -> Void

    @Environment(ItemStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var starter: ListStarter?
    @State private var addOns = ListAddOns()
    @State private var keepsDone = false
    @State private var stores = false
    @State private var shares = false
    @FocusState private var naming: Bool

    private var trimmed: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var canShare: Bool { Friends.shared.isAvailable }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    TextField("Name it", text: $name)
                        .font(.system(size: 24, weight: .heavy))
                        .focused($naming)
                        .submitLabel(.done)
                        .onSubmit { naming = false }
                        .padding(14)
                        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(naming ? Theme.primary : .clear, lineWidth: 2))

                    header("Each thing has · tap any")
                    FlowLayout(spacing: 7) {
                        ForEach(ListAddOns.AddOn.allCases) { addOn in
                            chip(addOn.chip, on: addOns.has(addOn)) { addOns.set(addOn, !addOns.has(addOn)) }
                        }
                    }
                    FlowLayout(spacing: 7) {
                        chip("📒 Keep what's done", on: keepsDone) { keepsDone.toggle() }
                        chip("📍 Pops up at stores", on: stores) { stores.toggle() }
                    }
                    Text(summary)
                        .font(.footnote)
                        .foregroundStyle(Theme.secondaryText)

                    header("Or start from a shortcut")
                    FlowLayout(spacing: 7) {
                        ForEach(ListStarter.all) { option in
                            chip("\(option.emoji) \(option.name)", on: starter == option) { pick(option) }
                        }
                    }

                    if canShare {
                        header("Who's on it?")
                        FlowLayout(spacing: 7) {
                            chip("🙂 Just me", on: !shares) { shares = false }
                            chip("👥 People or a 🔒 circle", on: shares) { shares = true }
                        }
                    }
                }
                .padding(16)
                .contentShape(Rectangle())
                .onTapGesture { naming = false }
            }
            // The keyboard never covers what's next (50.1): drag or tap away and it goes.
            .scrollDismissesKeyboard(.interactively)
            .background(Theme.background)
            .navigationTitle("New list")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Create") { create() }
                        .fontWeight(.bold)
                        .disabled(trimmed.isEmpty)
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") { naming = false }.fontWeight(.bold)
                }
            }
            .onAppear { naming = true }
        }
        .tint(Theme.primary)
    }

    /// A plain list, or what's on, so nothing is a surprise.
    private var summary: String {
        let on = ListAddOns.AddOn.allCases.filter { addOns.has($0) }.map(\.title)
        if on.isEmpty && !keepsDone && !stores {
            return "Tap nothing and it's a plain list: type, Return, done. Change anytime from ••• › Fields."
        }
        let done = keepsDone ? "Done things stay." : "Checked things fold away."
        return on.isEmpty ? done : "Each thing can have: \(on.joined(separator: ", ")). \(done)"
    }

    /// A shortcut just taps chips (52 A2). A name I typed stays; one a shortcut filled in
    /// follows it. Tap it again to clear its chips.
    private func pick(_ option: ListStarter) {
        naming = false
        if starter == option {
            starter = nil
            addOns = ListAddOns()
            keepsDone = false
            stores = false
            if trimmed == option.name { name = "" }
            return
        }
        if trimmed.isEmpty || ListStarter.all.contains(where: { $0.name == trimmed }) { name = option.name }
        starter = option
        addOns = option.addOns
        keepsDone = option.keepsDone
        stores = option.stores
    }

    private func create() {
        guard !trimmed.isEmpty else { return }
        // The shortcut's kind (plans bring grocery lists, Home suggests places) only if
        // its chips weren't changed into something else.
        let fitting = starter.flatMap { $0.addOns == addOns ? $0 : nil }
        let list = store.createList(name: trimmed, kind: fitting?.kind ?? .general, icon: fitting?.icon,
                                   addOns: addOns, keepsDone: keepsDone, stores: stores)
        Haptics.success()
        dismiss()
        onCreate(list, canShare && shares)
    }

    private func chip(_ title: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button {
            action()
            Haptics.tap()
        } label: {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(on ? Theme.onPrimary : Theme.text)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(on ? Theme.primary : Theme.surface, in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func header(_ text: String) -> some View {
        Text(text.uppercased())
            .font(.caption.weight(.bold))
            .foregroundStyle(Theme.secondaryText)
            .padding(.top, 4)
    }
}
