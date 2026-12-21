import SwiftUI

/// ••• › Add-ons (48.3): turn on only what this list needs. Up to 3 ratings, each in its
/// own style. Turning one off hides it; nothing on the list is lost.
struct ListAddOnsView: View {
    let list: ItemList

    @Environment(ItemStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var addOns: ListAddOns
    @State private var ratingsOn: Bool

    init(list: ItemList) {
        self.list = list
        // The whole set, hidden ones too, so saving never loses them.
        _addOns = State(initialValue: list.addOns ?? .defaults(for: list.kind))
        _ratingsOn = State(initialValue: list.features.hasRatings)
    }

    /// Only what the list's purpose offers (50.0). Before one is picked: all but 🙋.
    private func offers(_ addOn: ListAddOns.AddOn) -> Bool {
        list.purpose?.offers.contains(addOn) ?? (addOn != .claims)
    }

    var body: some View {
        NavigationStack {
            Form {
                if let purpose = list.purpose {
                    Section {
                        EmptyView()
                    } footer: {
                        Text("\(purpose.emoji) \(purpose.title): only the add-ons that fit. Change what it's for from ••• on the list.")
                    }
                }
                if offers(.ratings) {
                Section {
                    Toggle(isOn: Binding(get: { ratingsOn }, set: { on in
                        ratingsOn = on
                        if on && addOns.ratings.isEmpty {
                            addOns.ratings = [RatingScale(name: "Rating", style: .stars)]
                        }
                    })) {
                        Label("Ratings", systemImage: "star")
                    }
                    if ratingsOn {
                        ForEach($addOns.ratings) { $scale in
                            ratingRow($scale)
                        }
                        .onDelete { addOns.ratings.remove(atOffsets: $0) }
                        if addOns.ratings.count < ListAddOns.maxRatings {
                            Button {
                                addOns.ratings.append(RatingScale(name: "", style: .hearts))
                            } label: {
                                Label("Add a rating", systemImage: "plus")
                                    .font(.subheadline.weight(.semibold))
                            }
                        }
                    }
                } footer: {
                    Text("Up to 3. Each person rates on their own. 👍 Votes: everyone taps what they want, then sort by most votes.")
                }
                }

                Section {
                    ForEach(ListAddOns.AddOn.allCases.filter { $0 != .ratings && offers($0) }) { addOn in
                        toggle("\(addOn.emoji) \(addOn.title(for: list.purpose))", addOn.example(for: list.purpose),
                               Binding(get: { addOns.has(addOn) }, set: { addOns.set(addOn, $0) }))
                    }
                } footer: {
                    Text("Change anytime. Off hides it, nothing is lost.")
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle("Add-ons")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { save() }
                        .fontWeight(.bold)
                }
            }
        }
        .tint(Theme.primary)
    }

    private func save() {
        var picked = addOns
        if !offers(.ratings) {
            // Not offered here: kept as it was, just hidden.
        } else if !ratingsOn {
            picked.ratings = []
        } else {
            picked.ratings = picked.ratings.map { scale in
                var named = scale
                let name = scale.name.trimmingCharacters(in: .whitespacesAndNewlines)
                named.name = name.isEmpty ? scale.style.title : name
                return named
            }
        }
        // Ratings I had and took off stay on the things; they just don't show.
        store.setAddOns(picked, of: list)
        Haptics.tap()
        dismiss()
    }

    private func ratingRow(_ scale: Binding<RatingScale>) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField("Name it (Taste, Vibe…)", text: scale.name)
                .font(.body.weight(.semibold))
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(RatingScale.Style.allCases) { style in
                        let on = scale.wrappedValue.style == style
                        Button {
                            scale.wrappedValue.style = style
                            Haptics.tap()
                        } label: {
                            Text(style.chip)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(on ? Theme.onPrimary : Theme.text)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 7)
                                .background(on ? Theme.primary : Theme.background, in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(style.title)
                        .accessibilityAddTraits(on ? .isSelected : [])
                    }
                }
            }
        }
        .padding(.vertical, 4)
    }

    private func toggle(_ title: String, _ detail: String, _ on: Binding<Bool>) -> some View {
        Toggle(isOn: on) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(Theme.secondaryText)
            }
        }
    }
}
