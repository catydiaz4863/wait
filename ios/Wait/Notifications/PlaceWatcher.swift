import CoreLocation
import UserNotifications

/// Watches my tagged places (and nothing else) with iOS region monitoring: the iPhone
/// itself watches a circle around each one and wakes wait. only on "arrived at Gym" or
/// "left Gym". No trail, no other places, nothing saved about visits beyond the
/// arrival time of the one I'm at. See Logic/Visits.swift.
///
/// Created at launch (AppDelegate), so iOS can hand over region events even when it
/// had to relaunch wait. in the background to deliver them.
final class PlaceWatcher: NSObject {
    static let shared = PlaceWatcher()

    private let manager = CLLocationManager()
    private let center = UNUserNotificationCenter.current()
    private let defaults = UserDefaults.standard
    private static let arrivalsKey = "myPlaceArrivals"
    /// "I'm here now" waiting for a fresh fix.
    private var waitingForFix: [CheckedContinuation<CLLocation?, Never>] = []
    /// Big enough for GPS to be sure, small enough not to fire next door.
    static let radius: CLLocationDistance = 120

    private override init() {
        super.init()
        manager.delegate = self
    }

    var status: CLAuthorizationStatus { manager.authorizationStatus }
    var hasAlways: Bool { status == .authorizedAlways }

    /// Asks iOS for "Always" (first "While using", then the upgrade). Only from My places.
    func requestAlways() {
        manager.requestAlwaysAuthorization()
    }

    /// Watches exactly my places while My places is on and "Always" is allowed; otherwise
    /// watches nothing. Call after any change to the level or my places.
    func refresh() {
        let wanted = LocationLevel.current == .myPlaces && hasAlways
            && CLLocationManager.isMonitoringAvailable(for: CLCircularRegion.self)
        let places = wanted ? MyPlaces.load() : []
        let ids = Set(places.map(\.id))

        for region in manager.monitoredRegions where !ids.contains(region.identifier) {
            manager.stopMonitoring(for: region)
        }
        for place in places {
            let region = CLCircularRegion(
                center: CLLocationCoordinate2D(latitude: place.place.latitude, longitude: place.place.longitude),
                radius: min(Self.radius, manager.maximumRegionMonitoringDistance),
                identifier: place.id)
            region.notifyOnEntry = true
            region.notifyOnExit = true
            let same = manager.monitoredRegions.contains { existing in
                guard let existing = existing as? CLCircularRegion else { return false }
                return existing.identifier == place.id && existing.center.latitude == region.center.latitude
                    && existing.center.longitude == region.center.longitude
            }
            if !same { manager.startMonitoring(for: region) }
        }
        if !wanted {
            defaults.removeObject(forKey: Self.arrivalsKey)
            center.getPendingNotificationRequests { pending in
                let ours = pending.map(\.identifier).filter { $0.hasPrefix(Visits.idPrefix) }
                self.center.removePendingNotificationRequests(withIdentifiers: ours)
            }
        }
    }

    // MARK: - Arriving and leaving

    private func arrived(at place: MyPlace, now: Date = Date()) {
        var arrivals = defaults.dictionary(forKey: Self.arrivalsKey) as? [String: Double] ?? [:]
        arrivals[place.id] = now.timeIntervalSince1970
        defaults.set(arrivals, forKey: Self.arrivalsKey)

        let store = ItemStore.shared
        let nudges = Visits.arrival(
            at: place, habits: store.habits, loggedToday: loggedToday(store, now: now),
            lists: store.lists, entries: store.entries, items: store.items, now: now)
        for nudge in nudges {
            let content = UNMutableNotificationContent()
            content.title = nudge.title
            content.body = nudge.body
            content.sound = .default
            content.threadIdentifier = "visit"
            var info: [String: Any] = ["source": "visit", "placeId": place.id]
            if let habitId = nudge.habitId {
                NotificationSettings.apply(NotificationSettings.current().level(for: .habit), to: content)
                info["habitId"] = habitId
                content.categoryIdentifier = NotificationCategory.atHabit.rawValue
            }
            if let itemId = nudge.itemId {
                // Done · Not now · Drop it, handled like any item's notification.
                info["source"] = "item"
                info["itemID"] = itemId
                content.categoryIdentifier = NotificationCategory.resurface.rawValue
            }
            content.userInfo = info
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: nudge.after, repeats: false)
            center.add(UNNotificationRequest(identifier: nudge.id(for: place), content: content, trigger: trigger))
        }
    }

    private func left(_ place: MyPlace, now: Date = Date()) {
        // Left before the nudge was due: I was only passing by.
        let ids = Visits.Nudge.Kind.allCases.map { "\(Visits.idPrefix)\(place.id).\($0.rawValue)" }
        center.removePendingNotificationRequests(withIdentifiers: ids)

        var arrivals = defaults.dictionary(forKey: Self.arrivalsKey) as? [String: Double] ?? [:]
        let since = arrivals.removeValue(forKey: place.id).map { Date(timeIntervalSince1970: $0) }
        defaults.set(arrivals, forKey: Self.arrivalsKey)
        guard let since else { return }

        let store = ItemStore.shared
        guard let habit = Visits.autoLog(
            at: place, stayed: now.timeIntervalSince(since), habits: store.habits,
            loggedToday: loggedToday(store, now: now)) else { return }
        store.setCheck(habit, on: since, checked: true)

        let progress = store.progress(habit, now: now)
        let content = UNMutableNotificationContent()
        content.title = "\(habit.emoji) \(habit.name) logged"
        content.body = "You were at \(place.name). \(progress.thisWeek) of \(progress.target) this week."
        content.threadIdentifier = "visit"
        content.categoryIdentifier = NotificationCategory.habitLogged.rawValue
        content.userInfo = ["source": "visit", "placeId": place.id, "habitId": habit.id,
                            "day": Habits.dayKey(since, calendar: .current)]
        center.add(UNNotificationRequest(identifier: "\(Visits.idPrefix)\(place.id).logged", content: content, trigger: nil))
    }

    private func loggedToday(_ store: ItemStore, now: Date) -> Set<String> {
        let today = Habits.dayKey(now, calendar: .current)
        return Set(store.habits.filter { store.checkedDays($0).contains(today) }.map(\.id))
    }

    private func place(for region: CLRegion) -> MyPlace? {
        MyPlaces.load().first { $0.id == region.identifier }
    }
}

extension PlaceWatcher: CLLocationManagerDelegate {
    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        DispatchQueue.main.async { self.refresh() }
    }

    func locationManager(_ manager: CLLocationManager, didEnterRegion region: CLRegion) {
        // Delivered on the main thread (the manager was made there), often with the app
        // woken in the background for a few seconds: do it right away.
        guard LocationLevel.current == .myPlaces, let place = place(for: region) else { return }
        arrived(at: place)
    }

    func locationManager(_ manager: CLLocationManager, didExitRegion region: CLRegion) {
        guard LocationLevel.current == .myPlaces, let place = place(for: region) else { return }
        left(place)
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        gotFix(locations.last)
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        gotFix(nil)
    }

    func locationManager(_ manager: CLLocationManager, monitoringDidFailFor region: CLRegion?, withError error: Error) {
        print("wait.: can't watch \(region?.identifier ?? "a place"): \(error)")
    }
}

extension PlaceWatcher {
    /// Where I am right now, as a place ("I'm here now" when tagging). Nil without permission.
    func currentPlace() async -> Place? {
        guard [.authorizedAlways, .authorizedWhenInUse].contains(status), let here = await freshLocation() else {
            return nil
        }
        let mark = try? await CLGeocoder().reverseGeocodeLocation(here).first
        return Place(
            name: mark?.areasOfInterest?.first ?? mark?.name ?? "Here",
            address: Place.address(number: mark?.subThoroughfare, street: mark?.thoroughfare, city: mark?.locality),
            latitude: here.coordinate.latitude,
            longitude: here.coordinate.longitude)
    }

    /// The last fix if it's from the last 2 minutes, otherwise one new one.
    private func freshLocation() async -> CLLocation? {
        if let last = manager.location, -last.timestamp.timeIntervalSinceNow < 120 { return last }
        return await withCheckedContinuation { continuation in
            waitingForFix.append(continuation)
            manager.requestLocation()
        }
    }

    fileprivate func gotFix(_ location: CLLocation?) {
        let waiting = waitingForFix
        waitingForFix = []
        waiting.forEach { $0.resume(returning: location) }
    }
}
