import SwiftUI

/// ＋ on Lists (50.1–50.3), in 3 short steps, each with a way through:
/// 1. Name it and pick what it's for, or a template.
/// 2. "What can it have?": every add-on its purpose offers, all off (a template's are
///    on and say so). Skip keeps them as they are.
/// 3. Share it, or not now.
struct NewListView: View {
    /// The list made, and whether to share it next.
    let onCreate: (ItemList, Bool) -> Void

    @Environment(ItemStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var step = 0
    @State private var name = ""
    @State private var purpose: ItemList.Purpose?
    @State private var starter: ListStarter?
    @State private var addOns = ListAddOns()
    @State private var shares = false
    @FocusState private var naming: Bool

    private var trimmed: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var canShare: Bool { Friends.shared.isAvailable }
    private var lastStep: Int { canShare ? 2 : 1 }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    dots
                    switch step {
                    case 0: nameStep
                    case 1: addOnsStep
                    default: shareStep
                    }
                }
                .padding(16)
                .contentShape(Rectangle())
                .onTapGesture { naming = false }
            }
            // The keyboard never covers what's next (50.1): drag or tap away and it goes.
            .scrollDismissesKeyboard(.interactively)
            .background(Theme.background)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    if step == 0 {
                        Button("Cancel") { dismiss() }
                    } else {
                        Button {
                            withAnimation { step -= 1 }
                        } label: {
                            Image(systemName: "chevron.left")
                        }
                        .accessibilityLabel("Back")
                    }
                }
                if step == 1 {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Skip") { next() }
                    }
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") { naming = false }.fontWeight(.bold)
                }
            }
            .safeAreaInset(edge: .bottom) {
                Button {
                    next()
                } label: {
                    Text(step == lastStep ? "Make the list" : "Next")
                        .font(.body.weight(.bold))
                        .frame(maxWidth: .infinity, minHeight: 48)
                }
                .buttonStyle(.borderedProminent)
                .disabled(trimmed.isEmpty || purpose == nil)
                .padding(.horizontal, 16)
                .padding(.bottom, 8)
                .background(Theme.background)
            }
            .onAppear { naming = true }
        }
        .tint(Theme.primary)
    }

    private var title: String {
        switch step {
        case 0: return "New list"
        case 1: return "What can it have?"
        default: return "Share it?"
        }
    }

    private var dots: some View {
        HStack(spacing: 5) {
            ForEach(0...lastStep, id: \.self) { i in
                Capsule()
                    .fill(i == step ? Theme.primary : Theme.surface)
                    .frame(width: i == step ? 22 : 7, height: 7)
            }
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement()
        .accessibilityLabel("Step \(step + 1) of \(lastStep + 1)")
    }

    // MARK: Step 1: name and purpose

    @ViewBuilder private var nameStep: some View {
        TextField("Name it", text: $name)
            .font(.system(size: 24, weight: .heavy))
            .focused($naming)
            .submitLabel(.done)
            .onSubmit { naming = false }
            .padding(14)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(naming ? Theme.primary : .clear, lineWidth: 2))

        header("What's it for?")
        ForEach(ItemList.Purpose.allCases) { option in
            PurposeCard(purpose: option, on: purpose == option) {
                naming = false
                if purpose != option {
                    purpose = option
                    // A template for another purpose doesn't fit anymore.
                    if starter?.purpose != option {
                        if let starter, trimmed == starter.name { name = "" }
                        starter = nil
                        addOns = ListAddOns()
                    }
                }
            }
        }

        header("Or a template")
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(ListStarter.all) { starterTile($0) }
            }
        }
        Text("A template is a list with a few add-ons already on. You'll see which next.")
            .font(.footnote)
            .foregroundStyle(Theme.secondaryText)
    }

    private func starterTile(_ option: ListStarter) -> some View {
        let on = starter == option
        return Button {
            naming = false
            // A name I typed stays; one a template filled in follows the template.
            if trimmed.isEmpty || ListStarter.all.contains(where: { $0.name == trimmed }) { name = option.name }
            starter = option
            purpose = option.purpose
            addOns = option.addOns
            Haptics.tap()
        } label: {
            VStack(spacing: 4) {
                Text(option.emoji).font(.title2)
                Text(option.name)
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(Theme.text)
                    .lineLimit(1)
            }
            .frame(width: 78, height: 66)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(on ? Theme.primary : .clear, lineWidth: 2))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    // MARK: Step 2: add-ons

    @ViewBuilder private var addOnsStep: some View {
        if let purpose {
            Text(starter.map { "\($0.emoji) \($0.name) picked these for you. Tap to change." }
                 ?? "\(purpose.emoji) \(purpose.title) · tap what \(trimmed) needs")
                .font(.subheadline)
                .foregroundStyle(Theme.secondaryText)
            AddOnTiles(purpose: purpose, addOns: $addOns,
                       fromTemplate: Set(starter.map { s in ListAddOns.AddOn.allCases.filter { s.addOns.has($0) } } ?? []))
            Text("Change anytime from ••• › Add-ons. Turning one off hides it, nothing is lost.")
                .font(.footnote)
                .foregroundStyle(Theme.secondaryText)
        }
    }

    // MARK: Step 3: share

    @ViewBuilder private var shareStep: some View {
        if let purpose {
            VStack(alignment: .leading, spacing: 2) {
                Text("\(starter?.emoji ?? purpose.emoji) \(trimmed)")
                    .font(.headline)
                    .foregroundStyle(Theme.text)
                Text(([purpose.title] + purpose.offers.filter { addOns.has($0) }.map { "\($0.emoji) \($0.title(for: purpose))" })
                        .joined(separator: " · "))
                    .font(.caption)
                    .foregroundStyle(Theme.secondaryText)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        VStack(spacing: 0) {
            shareRow("🙂 Just me", nil, on: !shares) { shares = false }
            Divider()
            shareRow("👥 People or a 🔒 circle", "They can edit, or 👀 only look", on: shares) { shares = true }
        }
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        Text("You can share later from 👥 on the list.")
            .font(.footnote)
            .foregroundStyle(Theme.secondaryText)
    }

    private func shareRow(_ title: String, _ detail: String?, on: Bool, action: @escaping () -> Void) -> some View {
        Button {
            action()
            Haptics.tap()
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.body.weight(.semibold)).foregroundStyle(Theme.text)
                    if let detail {
                        Text(detail).font(.caption).foregroundStyle(Theme.secondaryText)
                    }
                }
                Spacer()
                if on {
                    Image(systemName: "checkmark").fontWeight(.bold).foregroundStyle(Theme.primary)
                }
            }
            .padding(12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    // MARK: Moving on

    private func next() {
        naming = false
        if step < lastStep {
            withAnimation { step += 1 }
        } else {
            create()
        }
    }

    private func create() {
        guard !trimmed.isEmpty, let purpose else { return }
        let list = store.createList(name: trimmed, kind: starter?.kind ?? purpose.blankKind, icon: starter?.icon,
                                   purpose: purpose, addOns: addOns.masked(for: purpose))
        Haptics.success()
        dismiss()
        onCreate(list, canShare && shares)
    }

    private func header(_ text: String) -> some View {
        Text(text.uppercased())
            .font(.caption.weight(.bold))
            .foregroundStyle(Theme.secondaryText)
            .padding(.top, 4)
    }
}
