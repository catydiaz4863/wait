import SwiftUI

/// "New near you": places Apple Maps found around me that aren't on my lists. Each
/// can go on my to-try list, become where a plan happens, or open in Google Maps
/// for reviews and ratings (Apple Maps search doesn't give ratings).
struct NearbySection: View {
    let discover: Discover.Request
    let found: [Discover.Found]
    let note: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(discover.reason.isEmpty ? "New near you" : "New near you · \(discover.reason)",
                  systemImage: "location.magnifyingglass")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Theme.secondaryText)
            if let note {
                Text(note)
                    .font(.footnote)
                    .foregroundStyle(Theme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            ForEach(found) { spot in
                NearbyRow(found: spot, planId: discover.itemId)
            }
        }
    }
}

/// One new place: name, what it is, how far; Save to try · Go here · Reviews.
struct NearbyRow: View {
    let found: Discover.Found
    /// The plan "Go here" sets, if any.
    var planId: String?

    @Environment(ItemStore.self) private var store
    @Environment(\.openURL) private var openURL

    private var place: Place { found.place }

    private var saved: Bool {
        store.entries.contains { $0.place != nil && Discover.isKnown(place, known: [$0]) }
    }

    private var going: Bool {
        guard let planId, let item = store.items.first(where: { $0.id == planId }) else { return false }
        return item.place.map { Discover.normalized($0.name) == Discover.normalized(place.name) } ?? false
    }

    private var detail: String {
        let kind = (place.category ?? "").isEmpty ? nil : place.category?.capitalized
        return [kind, Discover.distance(found.meters), place.address.isEmpty ? nil : place.address]
            .compactMap { $0 }.joined(separator: " · ")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                if let url = place.mapsURL { openURL(url) }
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(place.name)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.text)
                    Text(detail)
                        .font(.caption)
                        .foregroundStyle(Theme.secondaryText)
                        .lineLimit(2)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            HStack(spacing: 8) {
                if planId != nil {
                    if going {
                        chip("Going", "checkmark", prominent: true) {}
                            .disabled(true)
                    } else {
                        chip("Go here", "mappin", prominent: true) {
                            if let planId { store.goHere(planId, place: place) }
                            Haptics.success()
                        }
                    }
                }
                if saved {
                    chip("Saved", "checkmark") {}
                        .disabled(true)
                } else {
                    chip("Save to try", "plus") {
                        store.saveToTry(place)
                        Haptics.success()
                    }
                }
                chip("Reviews", "star") {
                    if let url = place.googleMapsURL { openURL(url) }
                }
                .accessibilityHint("Opens Google Maps, with ratings and reviews")
            }
        }
        .padding(10)
        .background(Theme.background, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func chip(_ title: String, _ icon: String, prominent: Bool = false,
                      _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .font(.caption.weight(.bold))
                .lineLimit(1)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(prominent ? Theme.primary : Theme.surfaceSecondary, in: Capsule())
                .foregroundStyle(prominent ? Theme.onPrimary : Theme.text)
        }
        .buttonStyle(.plain)
    }
}

/// "Find new places" from a places list: quick ideas (what fits now, things I love)
/// or my own search, around where I am.
struct DiscoverSheet: View {
    @Environment(ItemStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var searched = ""
    @State private var found: [Discover.Found] = []
    @State private var note: String?
    @State private var searching = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack(spacing: 8) {
                        Image(systemName: "magnifyingglass")
                            .foregroundStyle(Theme.secondaryText)
                        TextField("Seafood, brunch, a quiet café…", text: $query)
                            .submitLabel(.search)
                            .onSubmit { Task { await search(query) } }
                    }
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(Discover.ideas(memories: store.memories, now: Date()), id: \.self) { idea in
                                Button(idea) {
                                    query = idea
                                    Task { await search(idea) }
                                }
                                .font(.subheadline.weight(.semibold))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 7)
                                .background(Theme.surfaceSecondary, in: Capsule())
                                .foregroundStyle(Theme.text)
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
                } footer: {
                    Text("Apple Maps, around where you are. Places already on your lists are left out. Reviews opens Google Maps for ratings.")
                }

                if searching {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text("Looking around you…")
                            .foregroundStyle(Theme.secondaryText)
                    }
                    .listRowBackground(Color.clear)
                } else if !searched.isEmpty {
                    Section {
                        if let note {
                            Text(note)
                                .font(.subheadline)
                                .foregroundStyle(Theme.secondaryText)
                        }
                        ForEach(found) { spot in
                            NearbyRow(found: spot)
                                .listRowInsets(EdgeInsets(top: 4, leading: 12, bottom: 4, trailing: 12))
                                .listRowBackground(Color.clear)
                        }
                    } header: {
                        Text("New near you · \(searched)")
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle("Find new places")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .tint(Theme.primary)
    }

    private func search(_ text: String) async {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !searching else { return }
        searching = true
        let result = await PlaceSearch.shared.nearby(text, known: store.entries)
        found = result.found
        note = result.problem
        searched = text
        searching = false
    }
}
