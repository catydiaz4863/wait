import CoreLocation
import MapKit
import SwiftUI

/// Apple Maps search for "Where?" fields: suggestions as I type, then the real place.
/// Uses my location (only while the app is open) so nearby places come first.
@MainActor
@Observable
final class PlaceSearch: NSObject {
    static let shared = PlaceSearch()

    private(set) var results: [MKLocalSearchCompletion] = []

    @ObservationIgnored private let completer = MKLocalSearchCompleter()
    @ObservationIgnored private let locations = CLLocationManager()
    @ObservationIgnored private var nearby: MKCoordinateRegion?

    private override init() {
        super.init()
        completer.delegate = self
        completer.resultTypes = [.pointOfInterest, .address]
        locations.delegate = self
        locations.desiredAccuracy = kCLLocationAccuracyKilometer
        useLastLocation()
    }

    var canUseLocation: Bool {
        [.authorizedWhenInUse, .authorizedAlways].contains(locations.authorizationStatus)
    }

    func search(_ text: String) {
        let query = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard query.count >= 2 else { return clear() }
        askForLocationOnce()
        if let nearby { completer.region = nearby }
        completer.queryFragment = query
    }

    func clear() {
        completer.cancel()
        if !results.isEmpty { results = [] }
    }

    /// The full place behind a suggestion (name, address, where it is).
    func place(for completion: MKLocalSearchCompletion) async -> Place? {
        let request = MKLocalSearch.Request(completion: completion)
        if let nearby { request.region = nearby }
        guard let item = try? await MKLocalSearch(request: request).start().mapItems.first else { return nil }
        return Self.place(from: item, fallbackName: completion.title)
    }

    /// Full results with where they are, for the map (up to 10, nearby first).
    func places(for text: String) async -> [Place] {
        askForLocationOnce()
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = text
        request.resultTypes = [.pointOfInterest, .address]
        if let nearby { request.region = nearby }
        guard let items = try? await MKLocalSearch(request: request).start().mapItems else { return [] }
        return items.prefix(10).map { Self.place(from: $0) }
    }

    /// The place behind a pasted Apple Maps or Google Maps link (short links are opened
    /// first). The real place at that spot when Maps knows it, so the address is right.
    func place(fromLink url: URL) async -> Place? {
        var url = url
        if MapLinks.needsOpening(url) {
            guard let opened = try? await URLSession.shared.data(from: url).1.url else { return nil }
            url = opened
        }
        guard let found = MapLinks.parse(url) else { return nil }

        if let lat = found.latitude, let lon = found.longitude {
            let spot = CLLocationCoordinate2D(latitude: lat, longitude: lon)
            let here = CLLocation(latitude: lat, longitude: lon)
            // A business with that name right there?
            if let name = found.name {
                let request = MKLocalSearch.Request()
                request.naturalLanguageQuery = name
                request.region = MKCoordinateRegion(center: spot, latitudinalMeters: 600, longitudinalMeters: 600)
                if let items = try? await MKLocalSearch(request: request).start().mapItems,
                   let match = items.first(where: { ($0.placemark.location?.distance(from: here) ?? .infinity) < 250 }) {
                    return Self.place(from: match, fallbackName: name)
                }
            }
            let mark = try? await CLGeocoder().reverseGeocodeLocation(here).first
            return Place(
                name: found.name ?? mark?.areasOfInterest?.first ?? mark?.name ?? "Pinned place",
                address: Place.address(number: mark?.subThoroughfare, street: mark?.thoroughfare, city: mark?.locality),
                latitude: lat, longitude: lon)
        }
        guard let query = found.query else { return nil }
        guard var place = await places(for: query).first else { return nil }
        if let name = found.name, place.name.isEmpty || place.name == place.address { place.name = name }
        return place
    }

    static func place(from item: MKMapItem, fallbackName: String = "") -> Place {
        let mark = item.placemark
        return Place(
            name: item.name ?? mark.name ?? fallbackName,
            address: Place.address(number: mark.subThoroughfare, street: mark.thoroughfare, city: mark.locality),
            latitude: mark.coordinate.latitude,
            longitude: mark.coordinate.longitude,
            category: PlaceKind.name(for: item.pointOfInterestCategory))
    }

    /// New places for "seafood restaurant" around me, minus ones on my lists. Nil with
    /// the reason when it can't look (location off in Settings, or not allowed).
    func nearby(_ query: String, known: [ListEntry]) async -> (found: [Discover.Found], problem: String?) {
        guard LocationLevel.current != .off else {
            return ([], "Turn on Search places in Settings → Location to find new places near you.")
        }
        guard let here = await whereIAm() else {
            return ([], "Allow location for wait. (Settings app → wait. → Location → While Using) to search near you.")
        }
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = query
        request.resultTypes = .pointOfInterest
        request.region = MKCoordinateRegion(
            center: here.coordinate, latitudinalMeters: Discover.radius * 2, longitudinalMeters: Discover.radius * 2)
        guard let items = try? await MKLocalSearch(request: request).start().mapItems else {
            return ([], "Couldn't search Apple Maps right now.")
        }
        let found = Discover.pick(items.map { Self.place(from: $0) }, around: here, known: known)
        return (found, found.isEmpty ? "Nothing new nearby for \"\(query)\"." : nil)
    }

    /// Where I am right now, asking for "While using" the first time. Waits a few
    /// seconds for a fix; nil if I said no or it can't tell.
    func whereIAm() async -> CLLocation? {
        if locations.authorizationStatus == .notDetermined { locations.requestWhenInUseAuthorization() }
        for _ in 0..<40 {  // up to ~8 s, for the permission prompt and a first fix
            let status = locations.authorizationStatus
            if status == .denied || status == .restricted { return nil }
            if canUseLocation {
                if let last = locations.location, -last.timestamp.timeIntervalSinceNow < 600 { return last }
                locations.requestLocation()
            }
            try? await Task.sleep(for: .milliseconds(200))
        }
        return canUseLocation ? locations.location : nil
    }

    /// What Maps calls a place I picked before places had kinds: the business with
    /// that name right there. "" when Maps doesn't say (or it's an address).
    func category(of place: Place) async -> String {
        let spot = CLLocationCoordinate2D(latitude: place.latitude, longitude: place.longitude)
        let here = CLLocation(latitude: place.latitude, longitude: place.longitude)
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = place.name
        request.resultTypes = .pointOfInterest
        request.region = MKCoordinateRegion(center: spot, latitudinalMeters: 500, longitudinalMeters: 500)
        guard let items = try? await MKLocalSearch(request: request).start().mapItems,
              let match = items.first(where: { ($0.placemark.location?.distance(from: here) ?? .infinity) < 150 })
        else { return "" }
        return PlaceKind.name(for: match.pointOfInterestCategory)
    }

    /// Looks up the kind of the places on my places lists that don't have one yet, a
    /// few at a time (Maps limits how often wait. can ask). Each is only looked up once.
    func fillKinds(in store: ItemStore, limit: Int = 12) async {
        guard LocationLevel.current != .off else { return }
        let placeLists = Set(store.lists.filter { $0.kind == .places && $0.deletedAt == nil }.map(\.id))
        let missing = store.entries
            .filter { placeLists.contains($0.listId) && $0.deletedAt == nil && $0.place != nil && $0.place?.category == nil }
            .prefix(limit)
        for entry in missing {
            guard let place = entry.place else { continue }
            let kind = await category(of: place)
            // It may have changed while Maps was looking.
            guard var latest = store.entries.first(where: { $0.id == entry.id }), latest.place != nil else { continue }
            latest.place?.category = kind
            store.update(latest)
        }
    }

    /// The first search asks iOS for "While using"; never again after that.
    private func askForLocationOnce() {
        switch locations.authorizationStatus {
        case .notDetermined:
            locations.requestWhenInUseAuthorization()
        case .authorizedWhenInUse, .authorizedAlways:
            if nearby == nil { locations.requestLocation() }
        default:
            break
        }
    }

    private func useLastLocation() {
        guard canUseLocation, let last = locations.location else { return }
        nearby = MKCoordinateRegion(center: last.coordinate, latitudinalMeters: 40_000, longitudinalMeters: 40_000)
    }
}

extension PlaceSearch: MKLocalSearchCompleterDelegate {
    nonisolated func completerDidUpdateResults(_ completer: MKLocalSearchCompleter) {
        MainActor.assumeIsolated {
            results = Array(completer.results.prefix(5))
        }
    }

    nonisolated func completer(_ completer: MKLocalSearchCompleter, didFailWithError error: Error) {
        MainActor.assumeIsolated { results = [] }
    }
}

extension PlaceSearch: CLLocationManagerDelegate {
    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        MainActor.assumeIsolated {
            if canUseLocation { locations.requestLocation() }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let last = locations.last else { return }
        let region = MKCoordinateRegion(center: last.coordinate, latitudinalMeters: 40_000, longitudinalMeters: 40_000)
        MainActor.assumeIsolated { nearby = region }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {}
}

/// A "Where?" row. Tapping it opens a place search (like Calendar's Location): a
/// search bar on top, real places from Apple Maps under it (unless location is Off
/// in Settings), and "Use …" to keep exactly what I typed. Nothing behind it moves.
struct PlaceField: View {
    let prompt: String
    @Binding var text: String
    @Binding var place: Place?
    /// What the row says once a place is picked: "Los Mariscos, 123 Main St" (standard)
    /// or just the name ("Target", for where to buy things).
    var fill: (Place) -> String = { $0.label }

    @State private var searching = false

    var body: some View {
        Button {
            searching = true
        } label: {
            HStack(spacing: 8) {
                if place != nil {
                    Image(systemName: "mappin.circle.fill")
                        .foregroundStyle(Theme.primary)
                        .accessibilityLabel("Place from Maps")
                }
                Text(text.isEmpty ? prompt : text)
                    .foregroundStyle(text.isEmpty ? Theme.secondaryText.opacity(0.7) : Theme.text)
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if !text.isEmpty {
                    Button {
                        text = ""
                        place = nil
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(Theme.secondaryText)
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("Clear")
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .sheet(isPresented: $searching) {
            PlaceSearchSheet(prompt: prompt, start: place == nil ? text : "", current: place) { picked, typed in
                if let picked {
                    place = picked  // before the text, so it reads right
                    text = fill(picked)
                } else {
                    place = nil
                    text = typed
                }
            }
        }
    }
}

/// The search screen behind a PlaceField: a map with a pin for each place found,
/// the list under it. Tapping a row uses that place; tapping a pin shows which one it
/// is first, with "Use".
private struct PlaceSearchSheet: View {
    let prompt: String
    let start: String
    let current: Place?
    /// (a place from Maps, nil) or (nil, exactly what I typed).
    let onDone: (Place?, String) -> Void

    @Environment(\.dismiss) private var dismiss
    @AppStorage(LocationLevel.storageKey) private var level = LocationLevel.search.rawValue
    @State private var query = ""
    @State private var active = true
    @State private var results: [Place] = []
    @State private var selected: Int?
    @State private var camera: MapCameraPosition = .userLocation(fallback: .automatic)
    @State private var loadingLink = false

    /// A pasted Apple Maps / Google Maps link, if that's what's in the search bar.
    private var link: URL? { MapLinks.url(in: query) }

    private var typed: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var searches: Bool { level != LocationLevel.off.rawValue }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if searches {
                    map
                        .frame(height: 230)
                }
                List {
                    if typed.isEmpty {
                        // Google's "Share" copies a name line and the link: take it all.
                        PasteButton(payloadType: String.self) { strings in
                            guard let text = strings.first else { return }
                            Task { @MainActor in query = text }
                        }
                        .buttonBorderShape(.capsule)
                        .labelStyle(.titleAndIcon)
                        .listRowSeparator(.hidden)
                    }
                    if let link {
                        Text(loadingLink ? "Opening the map link…" : (results.isEmpty ? "Couldn't find a place in that link." : "From \(link.host() ?? "the map link")"))
                            .font(.footnote)
                            .foregroundStyle(Theme.secondaryText)
                    } else if !typed.isEmpty {
                        Button {
                            finish(nil, typed)
                        } label: {
                            Label("Use \u{201C}\(typed)\u{201D}", systemImage: "text.cursor")
                                .foregroundStyle(Theme.text)
                        }
                    }
                    ForEach(Array(results.enumerated()), id: \.offset) { index, place in
                        Button {
                            finish(place, "")
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: selected == index ? "mappin.circle.fill" : "mappin.circle")
                                    .foregroundStyle(Theme.primary)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(place.name)
                                        .foregroundStyle(Theme.text)
                                    if !place.address.isEmpty, place.address != place.name {
                                        Text(place.address)
                                            .font(.caption)
                                            .foregroundStyle(Theme.secondaryText)
                                            .lineLimit(1)
                                    }
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .listStyle(.plain)
                .scrollDismissesKeyboard(.immediately)
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle("Where?")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $query, isPresented: $active,
                        placement: .navigationBarDrawer(displayMode: .always), prompt: prompt)
            .onSubmit(of: .search) {
                if link == nil, !typed.isEmpty { finish(nil, typed) }
            }
            // Searches a moment after I stop typing (typing again cancels it).
            .task(id: query) {
                if let link {
                    loadingLink = true
                    let found = await PlaceSearch.shared.place(fromLink: link)
                    guard !Task.isCancelled else { return }
                    loadingLink = false
                    show(found.map { [$0] } ?? [])
                    selected = found == nil ? nil : 0
                    return
                }
                guard searches else { return }
                guard typed.count >= 2 else { return show(current.map { [$0] } ?? []) }
                try? await Task.sleep(for: .milliseconds(300))
                guard !Task.isCancelled else { return }
                let found = await PlaceSearch.shared.places(for: typed)
                guard !Task.isCancelled else { return }
                show(found)
            }
            .onAppear {
                query = start
                active = true
                if let current {
                    show([current])
                    selected = 0
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
        .tint(Theme.primary)
    }

    private var map: some View {
        Map(position: $camera, selection: $selected) {
            UserAnnotation()
            ForEach(Array(results.enumerated()), id: \.offset) { index, place in
                Marker(place.name, coordinate: CLLocationCoordinate2D(latitude: place.latitude, longitude: place.longitude))
                    .tint(Theme.primary)
                    .tag(index)
            }
        }
        .mapControls { }
        .overlay(alignment: .bottom) {
            if let selected, results.indices.contains(selected) {
                let place = results[selected]
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(place.name).font(.subheadline.weight(.semibold))
                        if !place.address.isEmpty {
                            Text(place.address).font(.caption).foregroundStyle(Theme.secondaryText).lineLimit(1)
                        }
                    }
                    Spacer()
                    Button("Use") { finish(place, "") }
                        .buttonStyle(.borderedProminent)
                }
                .padding(12)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
                .padding(10)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.smooth(duration: 0.25), value: selected)
    }

    private func show(_ places: [Place]) {
        results = places
        if let selected, !places.indices.contains(selected) { self.selected = nil }
        guard !places.isEmpty else { return }
        withAnimation(.smooth(duration: 0.4)) { camera = .automatic }
    }

    private func finish(_ place: Place?, _ text: String) {
        onDone(place, text)
        if place != nil { Haptics.tap() }
        dismiss()
    }
}

/// A tappable detail (place, phone, email, link). Places open in the Maps app I
/// picked in Settings → Location, or ask which.
struct DetailLinkRow<Content: View>: View {
    let link: DetailLink
    /// What the row looks like; standard: the link's icon and text.
    @ViewBuilder let content: () -> Content

    @AppStorage(MapsApp.storageKey) private var mapsApp = MapsApp.apple.rawValue
    @Environment(\.openURL) private var openURL
    @State private var asks = false

    init(link: DetailLink, @ViewBuilder content: @escaping () -> Content) {
        self.link = link
        self.content = content
    }

    var body: some View {
        Button {
            guard let google = link.googleURL else { return openURL(link.url) }
            switch MapsApp(rawValue: mapsApp) ?? .apple {
            case .apple: openURL(link.url)
            case .google: openURL(google)
            case .ask: asks = true
            }
        } label: {
            content()
        }
        .confirmationDialog("Open \(link.text) in", isPresented: $asks, titleVisibility: .visible) {
            Button("Apple Maps") { openURL(link.url) }
            if let google = link.googleURL {
                Button("Google Maps") { openURL(google) }
            }
        }
    }
}

extension DetailLinkRow where Content == AnyView {
    init(link: DetailLink) {
        self.init(link: link) {
            AnyView(Label(link.text, systemImage: link.systemImage).lineLimit(2))
        }
    }
}

/// Place suggestions for a field that isn't a PlaceField (the add bar on a list):
/// up to 5 rows; tapping one hands back the full place.
struct PlaceSuggestionRows: View {
    let onPick: (Place) -> Void

    @State private var search = PlaceSearch.shared

    var body: some View {
        ForEach(search.results, id: \.self) { result in
            Button {
                Task {
                    guard let place = await search.place(for: result) else { return }
                    search.clear()
                    onPick(place)
                }
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: "mappin.circle")
                        .foregroundStyle(Theme.primary)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(result.title)
                            .foregroundStyle(Theme.text)
                        if !result.subtitle.isEmpty {
                            Text(result.subtitle)
                                .font(.caption)
                                .foregroundStyle(Theme.secondaryText)
                                .lineLimit(1)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }
}

/// A small, still map with a pin on a place I picked (details, chat cards).
struct PlaceMapPreview: View {
    let place: Place
    var height: CGFloat = 150

    var body: some View {
        let spot = CLLocationCoordinate2D(latitude: place.latitude, longitude: place.longitude)
        Map(initialPosition: .region(MKCoordinateRegion(center: spot, latitudinalMeters: 700, longitudinalMeters: 700))) {
            Marker(place.name, coordinate: spot)
                .tint(Theme.primary)
        }
        .mapControls { }
        .allowsHitTesting(false)
        .frame(height: height)
        .accessibilityLabel("Map of \(place.label)")
    }
}
