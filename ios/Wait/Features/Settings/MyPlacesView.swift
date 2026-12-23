import SwiftUI

/// My places, inside Settings → Location: the only places wait. ever notices.
/// The editor sheet lives on the Form around this (see `myPlacesEditor`): a sheet on a
/// Section is copied onto every row, so they'd all try to open at once.
struct MyPlacesSection: View {
    @Environment(ItemStore.self) private var store
    @Binding var places: [MyPlace]
    @Binding var editing: MyPlaceEditor.Target?

    var body: some View {
        Section {
            ForEach(places) { place in
                Button {
                    editing = .edit(place)
                } label: {
                    HStack(spacing: 12) {
                        Text(place.emoji).font(.title3)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(place.name).foregroundStyle(Theme.text)
                            Text(summary(place))
                                .font(.caption)
                                .foregroundStyle(Theme.secondaryText)
                        }
                        Spacer()
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            ForEach(suggestions) { suggestion in
                Button {
                    editing = .new(suggestion)
                } label: {
                    Label("Add \(suggestion.emoji) \(suggestion.name)", systemImage: "plus.circle")
                }
            }
            if places.count < MyPlace.limit {
                Button {
                    editing = .new(nil)
                } label: {
                    Label("Tag a place", systemImage: "mappin.and.ellipse")
                }
            }
        } header: {
            Text("My places")
        } footer: {
            Text(brand: "wait. only notices these. Driving past doesn't count: you have to stay a bit. "
                 + "Kept on this phone only.")
        }
    }

    private func summary(_ place: MyPlace) -> String {
        var parts: [String] = []
        if let habit = store.habits.first(where: { $0.id == place.habitId && $0.deletedAt == nil }) {
            parts.append(place.mode == .auto
                         ? "✅ Logs \(habit.name)" + (place.stayMinutes.map { " · stays \($0) min" } ?? "")
                         : "Asks to log \(habit.name)")
        }
        if let shop = place.store { parts.append("🔔 What to buy at \(shop)") }
        return parts.isEmpty ? place.place.label : parts.joined(separator: " · ")
    }

    /// One tap from things that already have a place: habits (the gym) and the stores
    /// on my shopping lists.
    private var suggestions: [MyPlace] {
        guard places.count < MyPlace.limit else { return [] }
        let tagged = places
        var out: [MyPlace] = []
        for habit in store.habits where habit.deletedAt == nil {
            guard let spot = habit.place, !tagged.contains(where: { $0.habitId == habit.id }) else { continue }
            out.append(MyPlace(name: habit.name, emoji: habit.emoji, place: spot, habitId: habit.id))
        }
        let shoppingLists = Set(store.lists.filter { $0.kind == .shopping }.map(\.id))
        var seenStores = Set(tagged.compactMap { $0.store.map(Visits.simplified) })
        for entry in store.entries where shoppingLists.contains(entry.listId) {
            guard let shop = entry.store, let spot = entry.place,
                  seenStores.insert(Visits.simplified(shop)).inserted else { continue }
            out.append(MyPlace(name: shop, emoji: "🛒", place: spot, store: shop))
        }
        return Array(out.prefix(3))
    }
}

extension View {
    /// Opens the My places editor for `editing` and saves what comes back into `places`.
    func myPlacesEditor(_ editing: Binding<MyPlaceEditor.Target?>, places: Binding<[MyPlace]>) -> some View {
        sheet(item: editing) { target in
            MyPlaceEditor(target: target) { saved in
                MyPlaces.tag(saved, in: &places.wrappedValue)
            } onDelete: { gone in
                places.wrappedValue.removeAll { $0.id == gone.id }
                MyPlaces.save(places.wrappedValue)
                PlaceWatcher.shared.refresh()
            }
        }
    }
}

extension MyPlaces {
    /// Saves a tagged place, turns My places on and, only now, asks iOS for location.
    static func tag(_ saved: MyPlace, in places: inout [MyPlace]) {
        if let index = places.firstIndex(where: { $0.id == saved.id }) {
            places[index] = saved
        } else {
            places.append(saved)
        }
        save(places)
        if LocationLevel.current != .myPlaces {
            UserDefaults.standard.set(LocationLevel.myPlaces.rawValue, forKey: LocationLevel.storageKey)
        }
        if !PlaceWatcher.shared.hasAlways { PlaceWatcher.shared.requestAlways() }
        PlaceWatcher.shared.refresh()
    }
}

/// Tag a place or change one.
struct MyPlaceEditor: View {
    enum Target: Identifiable {
        /// A new place, maybe started from a suggestion.
        case new(MyPlace?)
        /// A new place, starting from a name ("Costco", from a list's stores).
        case named(String)
        case edit(MyPlace)

        var id: String {
            switch self {
            case .new(let start): return "new-\(start?.name ?? "")"
            case .named(let name): return "named-\(name)"
            case .edit(let place): return place.id
            }
        }
    }

    let target: Target
    let onSave: (MyPlace) -> Void
    let onDelete: (MyPlace) -> Void

    @Environment(ItemStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var emoji = "📍"
    @State private var whereText = ""
    @State private var place: Place?
    @State private var habitId: String?
    @State private var remindsShopping = false
    @State private var shop = ""
    @State private var mode = MyPlace.Mode.ask
    @State private var locating = false
    @State private var loaded = false

    private var existing: MyPlace? {
        if case .edit(let place) = target { return place }
        return nil
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    PlaceField(prompt: "Search: your gym, your Target…", text: $whereText, place: $place)
                    if let place {
                        PlaceMapPreview(place: place, height: 140)
                            .listRowInsets(EdgeInsets())
                    }
                    Button {
                        locating = true
                        Task {
                            if let here = await PlaceWatcher.shared.currentPlace() {
                                place = here
                                whereText = here.label
                                if name.isEmpty { name = here.name }
                            }
                            locating = false
                        }
                    } label: {
                        Label(locating ? "Finding you…" : "I'm here now", systemImage: "location.fill")
                    }
                    .disabled(locating)
                } header: {
                    Text("Where")
                } footer: {
                    Text("Pick your own one: the Target you actually go to. Tag two if you go to both.")
                }

                Section("Name") {
                    HStack {
                        TextField("📍", text: $emoji)
                            .frame(width: 44)
                            .multilineTextAlignment(.center)
                            .onChange(of: emoji) { _, typed in
                                if typed.count > 1, let last = typed.last { emoji = String(last) }
                            }
                        TextField("Gym, Target on Maple…", text: $name)
                    }
                }

                Section {
                    Picker("Logs a habit", selection: $habitId) {
                        Text("None").tag(String?.none)
                        ForEach(store.habits) { habit in
                            Text("\(habit.emoji) \(habit.name)").tag(String?.some(habit.id))
                        }
                    }
                    if habitId != nil {
                        Picker("When I'm there", selection: $mode) {
                            Text("Ask me first").tag(MyPlace.Mode.ask)
                            Text("Log it for me").tag(MyPlace.Mode.auto)
                        }
                        .pickerStyle(.segmented)
                    }
                } header: {
                    Text("Habit")
                } footer: {
                    Text(mode == .auto
                         ? "After 20 minutes there, it's logged when you leave, with Undo."
                         : "After 20 minutes there: \"At the gym? Log it ✓\". Skipped if it's already logged today.")
                }

                Section {
                } footer: {
                    Text("Shopping here? Add this store to a list (Lists → the list → Stores), and a few minutes in you'll get "
                         + "\"🛒 At Target · eggs, milk…\". Nothing when the list is empty.")
                }

                if let existing {
                    Section {
                        Button("Stop watching this place", role: .destructive) {
                            onDelete(existing)
                            dismiss()
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle(existing == nil ? "Tag a place" : "Edit place")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                        .fontWeight(.semibold)
                        .disabled(place == nil || name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .onAppear(perform: load)
            .onChange(of: place) { _, picked in
                if let picked, name.isEmpty { name = picked.name }
                if let picked, remindsShopping, shop.isEmpty { shop = picked.name }
            }
            .onChange(of: remindsShopping) { _, on in
                if on, shop.isEmpty { shop = place?.name ?? name }
            }
        }
        .tint(Theme.primary)
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        let start: MyPlace?
        switch target {
        case .new(let suggestion): start = suggestion
        case .edit(let place): start = place
        case .named(let typed):
            name = typed
            whereText = typed  // the search starts from it
            return
        }
        guard let start else { return }
        name = start.name
        emoji = start.emoji
        place = start.place
        whereText = start.place.label
        habitId = start.habitId
        remindsShopping = start.store != nil
        shop = start.store ?? ""
        mode = start.mode
    }

    private func save() {
        guard let place else { return }
        let trimmedShop = shop.trimmingCharacters(in: .whitespaces)
        var saved = existing ?? MyPlace(name: "", place: place)
        saved.name = name.trimmingCharacters(in: .whitespaces)
        saved.emoji = emoji.isEmpty ? "📍" : emoji
        saved.place = place
        saved.habitId = habitId
        saved.mode = mode
        saved.store = remindsShopping && !trimmedShop.isEmpty ? trimmedShop : nil
        onSave(saved)
        Haptics.success()
        dismiss()
    }
}

/// My places as its own page, from my profile (35.5). Still in Settings → Location too.
struct MyPlacesPage: View {
    @State private var places = MyPlaces.load()
    @State private var editing: MyPlaceEditor.Target?

    var body: some View {
        Form {
            MyPlacesSection(places: $places, editing: $editing)
            Section {
                VStack(alignment: .leading, spacing: 4) {
                    Text("What each place does").font(.subheadline.weight(.semibold))
                    Text("✅ logs a habit · 🔔 reminds you. Set them up from the habit or the to-do, and they show here.")
                        .font(.footnote).foregroundStyle(Theme.secondaryText)
                }
                .padding(.vertical, 2)
            } footer: {
                Text("🔒 Your location stays on your phone. Places are never sent anywhere.")
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .myPlacesEditor($editing, places: $places)
        .navigationTitle("My places")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { places = MyPlaces.load() }
    }
}
