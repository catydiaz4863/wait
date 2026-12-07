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
        let mark = item.placemark
        return Place(
            name: item.name ?? mark.name ?? completion.title,
            address: Place.address(number: mark.subThoroughfare, street: mark.thoroughfare, city: mark.locality),
            latitude: mark.coordinate.latitude,
            longitude: mark.coordinate.longitude)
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

/// A "Where?" text field that suggests real places as I type (unless location is Off
/// in Settings). Picking one fills in the name and address and remembers the spot;
/// typing over it makes it plain text again.
struct PlaceField: View {
    let prompt: String
    @Binding var text: String
    @Binding var place: Place?
    /// What the field says once a place is picked: "Los Mariscos, 123 Main St" (standard)
    /// or just the name ("Target", for where to buy things).
    var fill: (Place) -> String = { $0.label }

    @AppStorage(LocationLevel.storageKey) private var level = LocationLevel.search.rawValue
    @Environment(\.scrollToPlaceField) private var scrollTo
    @FocusState private var focused: Bool
    @State private var search = PlaceSearch.shared
    /// This field's row, so the form can scroll it to the top above the keyboard.
    @State private var anchor = UUID().uuidString

    private var searches: Bool { level != LocationLevel.off.rawValue }

    var body: some View {
        HStack(spacing: 8) {
            if place != nil {
                Image(systemName: "mappin.circle.fill")
                    .foregroundStyle(Theme.primary)
                    .accessibilityLabel("Place from Maps")
            }
            TextField(prompt, text: $text)
                .focused($focused)
                .submitLabel(.done)
        }
        .id(anchor)
        .onChange(of: text) { _, text in
            if let place, text != fill(place) { self.place = nil }
            guard searches, focused, place == nil else { return search.clear() }
            search.search(text)
        }
        .onChange(of: focused) { _, focused in
            if focused {
                scrollTo?.show(anchor)
                return
            }
            // A moment's grace, so tapping a suggestion still lands (nothing moves under it).
            Task {
                try? await Task.sleep(for: .milliseconds(400))
                guard !self.focused else { return }
                search.clear()
                withAnimation(.smooth(duration: 0.3)) { scrollTo?.done() }
            }
        }

        if searches, place == nil, !text.isEmpty {
            ForEach(search.results, id: \.self) { result in
                Button {
                    pick(result)
                } label: {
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
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint("Use this place")
            }
        }
    }

    private func pick(_ result: MKLocalSearchCompletion) {
        Task {
            if let found = await search.place(for: result) {
                place = found  // before the text, so the text change doesn't undo it
                text = fill(found)
            } else {
                text = result.subtitle.isEmpty ? result.title : "\(result.title), \(result.subtitle)"
            }
            search.clear()
            focused = false
            Haptics.tap()
        }
    }
}

/// A tappable detail (place, phone, email, link). Places open in the Maps app I
/// picked in Settings → Location, or ask which.
struct DetailLinkRow: View {
    let link: DetailLink

    @AppStorage(MapsApp.storageKey) private var mapsApp = MapsApp.apple.rawValue
    @Environment(\.openURL) private var openURL
    @State private var asks = false

    var body: some View {
        Button {
            guard let google = link.googleURL else { return openURL(link.url) }
            switch MapsApp(rawValue: mapsApp) ?? .apple {
            case .apple: openURL(link.url)
            case .google: openURL(google)
            case .ask: asks = true
            }
        } label: {
            Label(link.text, systemImage: link.systemImage)
                .lineLimit(2)
        }
        .confirmationDialog("Open \(link.text) in", isPresented: $asks, titleVisibility: .visible) {
            Button("Apple Maps") { openURL(link.url) }
            if let google = link.googleURL {
                Button("Google Maps") { openURL(google) }
            }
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

/// Lets a PlaceField scroll its form so it sits at the top, above the keyboard.
struct PlaceFieldScroller {
    let show: (String) -> Void
    let done: () -> Void
}

private struct ScrollToPlaceFieldKey: EnvironmentKey {
    static let defaultValue: PlaceFieldScroller? = nil
}

extension EnvironmentValues {
    var scrollToPlaceField: PlaceFieldScroller? {
        get { self[ScrollToPlaceFieldKey.self] }
        set { self[ScrollToPlaceFieldKey.self] = newValue }
    }
}

extension View {
    /// On a Form with a PlaceField: tapping it glides it to the top of the screen in one
    /// move, together with the keyboard, so neither covers it or its suggestions.
    func placeFieldScrolling() -> some View {
        modifier(PlaceFieldScrolling())
    }
}

private struct PlaceFieldScrolling: ViewModifier {
    /// Extra room at the bottom while a place field is in use, so even the last field
    /// can reach the top right away instead of waiting for the keyboard's room.
    @State private var room = false

    func body(content: Content) -> some View {
        ScrollViewReader { proxy in
            content
                .contentMargins(.bottom, room ? 420 : 0, for: .scrollContent)
                .environment(\.scrollToPlaceField, PlaceFieldScroller(
                    show: { id in
                        room = true
                        // One frame later, once the room is there; same curve as the keyboard.
                        DispatchQueue.main.async {
                            withAnimation(.smooth(duration: 0.3)) { proxy.scrollTo(id, anchor: .top) }
                        }
                    },
                    done: { room = false }))
        }
    }
}
