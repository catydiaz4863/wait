import Foundation

/// "A new wait. is ready": on a TestFlight build older than the newest one testers have,
/// a small card asks once to update. Later hides it until the next build; a quiet row
/// stays at the top of Settings until they update. Pure logic, unit-tested.
enum UpdateNotice {
    /// Where the app came from. Only TestFlight builds get the card: builds run from
    /// Xcode are always "new", and the App Store updates its own way.
    enum Source: Equatable {
        case testFlight, xcode, appStore
    }

    /// The newer build to tell them about, or nil.
    static func newer(current: Int, latest: Int?, source: Source) -> Int? {
        guard source == .testFlight, let latest, latest > current else { return nil }
        return latest
    }

    /// Pop the card up now: there's a newer build and they haven't said Later to it.
    static func popsUp(current: Int, latest: Int?, source: Source, dismissed: Int?) -> Bool {
        guard let newer = newer(current: current, latest: latest, source: source) else { return false }
        return newer > (dismissed ?? 0)
    }

    /// Asking the server at most this often, so opening the app over and over costs nothing.
    static let checkEvery: TimeInterval = 3600

    static func shouldCheck(lastChecked: Date?, now: Date) -> Bool {
        guard let lastChecked else { return true }
        return now.timeIntervalSince(lastChecked) >= checkEvery || now < lastChecked
    }

    /// This app's build number ("13" → 13).
    static func build(from info: [String: Any]) -> Int {
        Int((info["CFBundleVersion"] as? String) ?? "") ?? 0
    }

    /// Opens TestFlight: wait.'s own page when there's a public link, else TestFlight itself.
    static func testFlightURL(link: String?) -> URL {
        if let link, link.hasPrefix("https://testflight.apple.com/"), let url = URL(string: link) { return url }
        return URL(string: "itms-beta://")!
    }

    /// The fallback when TestFlight isn't on the phone: Apple's TestFlight page.
    static let testFlightWebPage = URL(string: "https://testflight.apple.com/")!
}
