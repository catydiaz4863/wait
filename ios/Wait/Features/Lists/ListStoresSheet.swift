import SwiftUI

/// The stores I shop at for one list ("Fresh-Mart", "Costco"). At any of them that's in
/// My places, the whole list comes up. Nothing is added to My places unless I tap
/// "Add to My places" myself.
struct ListStoresSheet: View {
    let listId: String

    @Environment(ItemStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @AppStorage(LocationLevel.storageKey) private var level = LocationLevel.search.rawValue
    @State private var places = MyPlaces.load()
    @State private var editingPlace: MyPlaceEditor.Target?
    @State private var newStore = ""
    @FocusState private var typing: Bool

    private var list: ItemList? { store.lists.first { $0.id == listId } }
    private var stores: [String] { list?.stores ?? [] }

    /// My places that aren't on this list yet, as one-tap adds.
    private var fromMyPlaces: [String] {
        var seen = Set(stores.map(Visits.simplified))
        return places.compactMap { place in
            let name = place.store ?? place.name
            guard seen.insert(Visits.simplified(name)).inserted,
                  !stores.contains(where: { Visits.matches(place, store: $0) }) else { return nil }
            return name
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ForEach(stores, id: \.self) { name in
                        storeRow(name)
                    }
                    .onDelete { offsets in
                        var kept = stores
                        kept.remove(atOffsets: offsets)
                        save(kept)
                    }
                    HStack(spacing: 12) {
                        Image(systemName: "plus.circle.fill")
                            .foregroundStyle(Theme.primary)
                        TextField("Add a store (Fresh-Mart, Costco…)", text: $newStore)
                            .textInputAutocapitalization(.words)
                            .focused($typing)
                            .submitLabel(.done)
                            .onSubmit { add(newStore) }
                    }
                } header: {
                    Text("Stores for \(list?.name ?? "this list")")
                } footer: {
                    Text(brand: "At any of these, wait. shows you the whole list. Grab whatever they have.")
                }

                if !fromMyPlaces.isEmpty {
                    Section("From My places") {
                        ForEach(fromMyPlaces, id: \.self) { name in
                            Button {
                                add(name)
                            } label: {
                                Label(name, systemImage: "plus.circle")
                            }
                        }
                    }
                }

                if level != LocationLevel.myPlaces.rawValue && !stores.isEmpty {
                    Section {
                        Label("To be reminded at the store, turn on My places in Settings → Location.",
                              systemImage: "location.slash")
                            .font(.footnote)
                            .foregroundStyle(Theme.secondaryText)
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle("Stores")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        add(newStore)
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
            .myPlacesEditor($editingPlace, places: $places)
        }
        .tint(Theme.primary)
    }

    /// "Fresh-Mart ✓ noticed" or "Costco · Add to My places".
    private func storeRow(_ name: String) -> some View {
        let tagged = places.contains { Visits.matches($0, store: name) }
        return HStack(spacing: 12) {
            Image(systemName: "storefront")
                .foregroundStyle(Theme.primary)
            VStack(alignment: .leading, spacing: 2) {
                Text(name)
                    .foregroundStyle(Theme.text)
                if tagged {
                    Text("In My places")
                        .font(.caption)
                        .foregroundStyle(Theme.secondaryText)
                }
            }
            Spacer(minLength: 0)
            if !tagged {
                Button("Add to My places") {
                    editingPlace = .named(name)
                }
                .font(.subheadline.weight(.semibold))
                .buttonStyle(.borderless)
            }
        }
    }

    private func add(_ text: String) {
        let name = text.trimmingCharacters(in: .whitespacesAndNewlines)
        newStore = ""
        guard !name.isEmpty, !stores.contains(where: { Visits.simplified($0) == Visits.simplified(name) }) else { return }
        save(stores + [name])
        Haptics.tap()
    }

    private func save(_ names: [String]) {
        guard var changed = list else { return }
        changed.stores = names.isEmpty ? nil : names
        store.update(changed)
    }
}
