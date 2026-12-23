import CoreLocation
import SwiftUI

/// How much wait. uses location: Off, Search places, or (next) My places.
struct LocationSettingsView: View {
    @AppStorage(LocationLevel.storageKey) private var level = LocationLevel.search.rawValue
    @AppStorage(MapsApp.storageKey) private var mapsApp = MapsApp.apple.rawValue
    @Environment(\.openURL) private var openURL
    @State private var status = CLLocationManager().authorizationStatus
    @State private var askedForAlways = false
    @State private var places = MyPlaces.load()
    @State private var editingPlace: MyPlaceEditor.Target?

    var body: some View {
        Form {
            Section {
                ForEach(LocationLevel.allCases) { option in
                    Button {
                        level = option.rawValue
                        Haptics.tap()
                        if option == .myPlaces, !PlaceWatcher.shared.hasAlways { PlaceWatcher.shared.requestAlways() }
                        PlaceWatcher.shared.refresh()
                    } label: {
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(option.title)
                                    .foregroundStyle(Theme.text)
                                Text(option.detail)
                                    .font(.caption)
                                    .foregroundStyle(Theme.secondaryText)
                            }
                            Spacer()
                            if option.rawValue == level {
                                Image(systemName: "checkmark")
                                    .foregroundStyle(Theme.primary)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            } footer: {
                Text(brand: "Your location stays on your phone. It's never sent to wait.'s backup or to the AI, only the places you pick. "
                     + "My places never keeps a record of where you've been.")
            }

            Section {
                Picker("Open places in", selection: $mapsApp) {
                    ForEach(MapsApp.allCases) { app in
                        Text(app.title).tag(app.rawValue)
                    }
                }
            } footer: {
                Text("Google Maps opens in its app if you have it, otherwise in Safari.")
            }

            if level == LocationLevel.myPlaces.rawValue {
                if status != .authorizedAlways {
                    Section {
                        Button(status == .notDetermined ? "Allow location" : "Allow \"Always\" in iOS Settings") {
                            if status == .notDetermined || status == .authorizedWhenInUse && !askedForAlways {
                                askedForAlways = true
                                PlaceWatcher.shared.requestAlways()
                            } else if let url = URL(string: UIApplication.openSettingsURLString) {
                                openURL(url)
                            }
                        }
                    } footer: {
                        Text(brand: "To notice you're at the gym when wait. is closed, iOS needs location set to \"Always\". "
                             + "Only your tagged places are watched, by the iPhone itself.")
                    }
                }
                MyPlacesSection(places: $places, editing: $editingPlace)
            }

            if level == LocationLevel.search.rawValue {
                Section {
                    LabeledContent("Nearby first", value: nearbyText)
                    if status == .denied || status == .restricted {
                        Button("Allow in iOS Settings") {
                            if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                        }
                    }
                } footer: {
                    Text(nearbyFooter)
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .myPlacesEditor($editingPlace, places: $places)
        .navigationTitle("Location")
        .navigationBarTitleDisplayMode(.inline)
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
            status = CLLocationManager().authorizationStatus
            PlaceWatcher.shared.refresh()
        }
    }

    private var nearbyText: String {
        switch status {
        case .authorizedWhenInUse, .authorizedAlways: return "On"
        case .notDetermined: return "Asks on first search"
        default: return "Off"
        }
    }

    private var nearbyFooter: String {
        switch status {
        case .authorizedWhenInUse, .authorizedAlways:
            return "Search shows places near you first, using your location only while wait. is open."
        case .notDetermined:
            return "The first time you search for a place, iOS asks if wait. can use your location while it's open."
        default:
            return "Search still works, just not sorted by what's near you."
        }
    }
}
