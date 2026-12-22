import SwiftUI

/// ••• › Fields (51.7): turn on only what this list needs, all off unless you want them.
/// Up to 3 ratings, each in its own style. Turning one off hides it; nothing is lost.
struct ListAddOnsView: View {
    let list: ItemList

    @Environment(ItemStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var addOns: ListAddOns
    @State private var ratingsOn: Bool
    @State private var keepsDone: Bool
    @State private var popsUp: Bool

    init(list: ItemList) {
        self.list = list
        _addOns = State(initialValue: list.features)
        _ratingsOn = State(initialValue: list.features.hasRatings)
        _keepsDone = State(initialValue: list.keepsDone)
        _popsUp = State(initialValue: list.stores != nil)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    toggle("📒 Keep what's done", "Off: checked things fold away. On: they stay under “Done”.", $keepsDone)
                    toggle("📍 Pops up at stores", "The list comes up at H-E-B, Target… Pick them on the list.", $popsUp)
                }

                Section {
                    Toggle(isOn: Binding(get: { ratingsOn }, set: { on in
                        ratingsOn = on
                        if on && addOns.ratings.isEmpty {
                            addOns.ratings = [RatingScale(name: "Rating", style: .stars)]
                        }
                    })) {
                        Label("Rating", systemImage: "star")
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

                Section {
                    ForEach(ListAddOns.AddOn.allCases.filter { $0 != .ratings }) { addOn in
                        toggle(addOn.chip, addOn.example,
                               Binding(get: { addOns.has(addOn) }, set: { addOns.set(addOn, $0) }))
                    }
                } header: {
                    Text("What each thing can have")
                } footer: {
                    Text("Change anytime. Off hides it, nothing is lost.")
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle("Fields")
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
        if !ratingsOn {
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
        store.setFields(picked, keepsDone: keepsDone, popsUp: popsUp, of: list)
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
