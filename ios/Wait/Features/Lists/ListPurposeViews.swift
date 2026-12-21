import SwiftUI

/// One purpose to pick (50.1): 🛒 To get, ✅ To do or 📒 To try & keep.
struct PurposeCard: View {
    let purpose: ItemList.Purpose
    let on: Bool
    let action: () -> Void

    var body: some View {
        Button {
            action()
            Haptics.tap()
        } label: {
            HStack(spacing: 12) {
                Text(purpose.emoji).font(.title2)
                VStack(alignment: .leading, spacing: 2) {
                    Text(purpose.title)
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(Theme.text)
                    Text(purpose.blurb)
                        .font(.caption)
                        .foregroundStyle(Theme.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                if on {
                    Image(systemName: "checkmark")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(Theme.primary)
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(on ? Theme.primarySoft : Theme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(on ? Theme.primary : .clear, lineWidth: 2))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// "What can it have?" (50.2, 50.6): every add-on its purpose offers, as a tile. Off
/// unless a template or the list's own things turned it on, and then it says why.
struct AddOnTiles: View {
    let purpose: ItemList.Purpose
    @Binding var addOns: ListAddOns
    var why: [ListAddOns.AddOn: String] = [:]
    /// "From the template" under the ones a template turned on.
    var fromTemplate: Set<ListAddOns.AddOn> = []

    var body: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
            ForEach(purpose.offers) { addOn in
                tile(addOn)
            }
        }
    }

    private func tile(_ addOn: ListAddOns.AddOn) -> some View {
        let on = addOns.has(addOn)
        let note = why[addOn] ?? (fromTemplate.contains(addOn) ? "From the template" : nil)
        return Button {
            addOns.set(addOn, !on)
            Haptics.tap()
        } label: {
            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text("\(addOn.emoji) \(addOn.title(for: purpose))")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(Theme.text)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    Spacer(minLength: 0)
                    Image(systemName: on ? "checkmark" : "plus")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(on ? Theme.primary : Theme.secondaryText)
                }
                Text(addOn == .ratings && on ? ratingsText : addOn.example(for: purpose))
                    .font(.caption2)
                    .foregroundStyle(Theme.secondaryText)
                    .lineLimit(2)
                if on, let note {
                    Text(note)
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(Theme.primary)
                        .lineLimit(2)
                }
            }
            .padding(10)
            .frame(maxWidth: .infinity, minHeight: 66, alignment: .topLeading)
            .background(on ? Theme.primarySoft : Theme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(on ? Theme.primary : .clear, lineWidth: 2))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(addOn.title(for: purpose)), \(on ? "on" : "off")")
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    /// "Taste ⭐ · Price 💲 · Vibe ❤️".
    private var ratingsText: String {
        addOns.ratings.map { "\($0.name) \($0.style.chip)" }.joined(separator: " · ")
    }
}

/// The small line under an old list's title (50.4): nothing is picked for me.
struct PurposeStrip: View {
    let onPick: (ItemList.Purpose) -> Void
    let onHide: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("What's this list for?")
                    .font(.footnote.weight(.bold))
                    .foregroundStyle(Theme.text)
                Spacer()
                Button(action: onHide) {
                    Image(systemName: "xmark")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(Theme.secondaryText)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Not now")
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(ItemList.Purpose.allCases) { purpose in
                        Button {
                            onPick(purpose)
                        } label: {
                            Text("\(purpose.emoji) \(purpose.title)")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(Theme.text)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(Theme.background, in: Capsule())
                        }
                        .buttonStyle(.borderless)
                    }
                }
            }
        }
        .padding(10)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
            .strokeBorder(Theme.primary.opacity(0.35), style: StrokeStyle(lineWidth: 1.5, dash: [5, 4])))
    }
}

/// Where the purpose sheet starts: with one tapped on the strip, or at "pick one" from •••.
struct PurposeStart: Identifiable {
    let purpose: ItemList.Purpose?
    var id: String { purpose?.rawValue ?? "pick" }
}

/// "What's this list for?" (50.5, 50.6): pick, see what will happen, Do it, then
/// "Want any add-ons?" with only what it already uses on.
struct PurposeSheet: View {
    let list: ItemList

    @Environment(ItemStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var picked: ItemList.Purpose?
    @State private var choosingAddOns = false
    @State private var addOns = ListAddOns()
    @State private var why: [ListAddOns.AddOn: String] = [:]

    init(list: ItemList, start: ItemList.Purpose?) {
        self.list = list
        _picked = State(initialValue: start)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if choosingAddOns, let picked {
                        Text("\(picked.emoji) \(picked.title) · \(list.name)")
                            .font(.subheadline)
                            .foregroundStyle(Theme.secondaryText)
                        AddOnTiles(purpose: picked, addOns: $addOns, why: why)
                        Text("Only what the list already uses is on, and it says why. Change anytime from ••• › Add-ons.")
                            .font(.footnote)
                            .foregroundStyle(Theme.secondaryText)
                    } else {
                        ForEach(ItemList.Purpose.allCases) { purpose in
                            PurposeCard(purpose: purpose, on: picked == purpose) { picked = purpose }
                        }
                        if let picked {
                            changes(picked)
                        }
                    }
                }
                .padding(16)
            }
            .background(Theme.background)
            .navigationTitle(choosingAddOns ? "Want any add-ons?" : "What's this list for?")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if choosingAddOns {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { saveAddOns() }.fontWeight(.bold)
                    }
                } else {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Back") { dismiss() }
                    }
                }
            }
            .safeAreaInset(edge: .bottom) {
                if !choosingAddOns, let picked {
                    Button {
                        doIt(picked)
                    } label: {
                        Text(picked == list.purpose ? "Keep it" : "Do it")
                            .font(.body.weight(.bold))
                            .frame(maxWidth: .infinity, minHeight: 48)
                    }
                    .buttonStyle(.borderedProminent)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 8)
                }
            }
        }
        .tint(Theme.primary)
    }

    private var entries: [ListEntry] { store.entries(in: list) }

    private func changes(_ purpose: ItemList.Purpose) -> some View {
        let done = entries.filter(\.isDone).count
        let hasClaims = store.claims.contains { $0.listId == list.id && $0.deletedAt == nil }
        let share = store.share(for: list.id)
        return VStack(alignment: .leading, spacing: 8) {
            Text("Make \(list.name) \(purpose.emoji) \(purpose.title)?")
                .font(.headline)
                .foregroundStyle(Theme.text)
            VStack(alignment: .leading, spacing: 0) {
                ForEach(ListPurpose.changes(list, to: purpose, done: done, hasClaims: hasClaims), id: \.self) { line in
                    Text(line)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.text)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 9)
                    Divider()
                }
            }
            .padding(.horizontal, 12)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            if let share, share.isGoing, !share.others.isEmpty {
                Text("👥 It's shared: everyone on it sees the change, and that you made it.")
                    .font(.footnote)
                    .foregroundStyle(Theme.secondaryText)
            }
        }
        .padding(.top, 6)
    }

    private func doIt(_ purpose: ItemList.Purpose) {
        let start = ListPurpose.startingAddOns(list, entries: entries, for: purpose)
        addOns = start.addOns
        why = start.why
        store.setPurpose(purpose, of: list, addOns: start.addOns)
        Haptics.success()
        withAnimation { choosingAddOns = true }
    }

    private func saveAddOns() {
        if let picked, let current = store.lists.first(where: { $0.id == list.id }) {
            store.setPurpose(picked, of: current, addOns: addOns)
        }
        Haptics.tap()
        dismiss()
    }
}
