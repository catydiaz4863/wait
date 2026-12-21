import SwiftUI

/// ＋ on Lists (48.2): name it, pick what happens when something's done, or start from a
/// template (a list with add-ons already on), and who's on it.
struct NewListView: View {
    /// The list made, and whether to share it next.
    let onCreate: (ItemList, Bool) -> Void

    @Environment(ItemStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var style: ItemList.Style = .gone
    @State private var starter: ListStarter?
    @State private var shares = false
    @FocusState private var naming: Bool

    private var trimmed: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    TextField("Name it", text: $name)
                        .font(.system(size: 24, weight: .heavy))
                        .focused($naming)
                        .submitLabel(.done)
                        .padding(14)
                        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))

                    title("What happens when it's done?")
                    HStack(spacing: 10) {
                        ForEach(ItemList.Style.allCases, id: \.self) { kind in
                            typeCard(kind)
                        }
                    }

                    title("Or start from a template")
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) {
                        ForEach(ListStarter.all) { starter in
                            starterTile(starter)
                        }
                        blankTile
                    }
                    Text("A template is just a list with add-ons already on. You can change them anytime.")
                        .font(.footnote)
                        .foregroundStyle(Theme.secondaryText)

                    if Friends.shared.isAvailable {
                        title("Who's on it?")
                        HStack(spacing: 8) {
                            chip("🙂 Just me", on: !shares) { shares = false }
                            chip("👥 People or a 🔒 circle", on: shares) { shares = true }
                        }
                    }
                }
                .padding(16)
            }
            .background(Theme.background)
            .navigationTitle("New list")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(shares ? "Next" : "Create") { create() }
                        .fontWeight(.bold)
                        .disabled(trimmed.isEmpty)
                }
            }
            .onAppear { naming = true }
        }
        .tint(Theme.primary)
    }

    private func create() {
        guard !trimmed.isEmpty else { return }
        let list = store.createList(name: trimmed, kind: starter?.kind ?? .general, icon: starter?.icon,
                                   style: style, addOns: starter?.addOns ?? ListAddOns())
        Haptics.success()
        dismiss()
        onCreate(list, shares)
    }

    private func title(_ text: String) -> some View {
        Text(text.uppercased())
            .font(.caption.weight(.bold))
            .foregroundStyle(Theme.secondaryText)
    }

    private func typeCard(_ kind: ItemList.Style) -> some View {
        let on = style == kind
        return Button {
            style = kind
            Haptics.tap()
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                Text(kind.emoji).font(.title2)
                Text(kind.title)
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(Theme.text)
                Text(kind.blurb)
                    .font(.caption)
                    .foregroundStyle(Theme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .padding(12)
            .background(on ? Theme.primarySoft : Theme.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(on ? Theme.primary : .clear, lineWidth: 2))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func starterTile(_ starter: ListStarter) -> some View {
        tile(starter.emoji, starter.name, on: self.starter == starter) {
            // A name I typed stays; one a template filled in follows the template.
            if trimmed.isEmpty || ListStarter.all.contains(where: { $0.name == trimmed }) { name = starter.name }
            self.starter = starter
            style = starter.style
        }
    }

    private var blankTile: some View {
        tile("＋", "Blank", on: starter == nil) {
            if ListStarter.all.contains(where: { $0.name == trimmed }) { name = "" }
            starter = nil
        }
    }

    private func tile(_ emoji: String, _ title: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button {
            action()
            Haptics.tap()
        } label: {
            VStack(spacing: 4) {
                Text(emoji).font(.title2)
                Text(title)
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(Theme.text)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .frame(maxWidth: .infinity, minHeight: 66)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(on ? Theme.primary : .clear, lineWidth: 2))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func chip(_ title: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button {
            action()
            Haptics.tap()
        } label: {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(on ? Theme.onPrimary : Theme.text)
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .background(on ? Theme.primary : Theme.surface, in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}
