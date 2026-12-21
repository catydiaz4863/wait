import XCTest
@testable import Wait

/// 🎁 What's new (50): once per update, never for a brand-new start.
final class WhatsNewTests: XCTestCase {
    private var defaults: UserDefaults!

    override func setUp() {
        defaults = UserDefaults(suiteName: "WhatsNewTests")
        defaults.removePersistentDomain(forName: "WhatsNewTests")
    }

    private let old = WhatsNew.Release(id: "a", date: "Dec 7", features: [])
    private let new = WhatsNew.Release(id: "b", date: "Dec 21", features: [])

    func testShowsTheNewestUnseenOnce() {
        XCTAssertEqual(WhatsNew.toShow(releases: [new, old], seen: ["a"]), new)
        XCTAssertNil(WhatsNew.toShow(releases: [new, old], seen: ["a", "b"]))
        XCTAssertNil(WhatsNew.toShow(releases: [new, old], seen: nil))  // not tracking yet
        XCTAssertNil(WhatsNew.toShow(releases: [], seen: []))
    }

    func testFreshStartSeesNothingButSomeoneSetUpDoes() {
        WhatsNew.startTracking(isSetUp: false, defaults)
        XCTAssertNil(WhatsNew.toShow(seen: WhatsNew.seen(defaults)))

        defaults.removePersistentDomain(forName: "WhatsNewTests")
        WhatsNew.startTracking(isSetUp: true, defaults)
        XCTAssertEqual(WhatsNew.toShow(seen: WhatsNew.seen(defaults)), WhatsNew.all.first)
        WhatsNew.markSeen(WhatsNew.all, defaults)
        XCTAssertNil(WhatsNew.toShow(seen: WhatsNew.seen(defaults)))
        // Tracking again changes nothing.
        WhatsNew.startTracking(isSetUp: true, defaults)
        XCTAssertNil(WhatsNew.toShow(seen: WhatsNew.seen(defaults)))
    }

    func testEveryReleaseHasAUniqueIdAndAFewLines() {
        XCTAssertEqual(Set(WhatsNew.all.map(\.id)).count, WhatsNew.all.count)
        for release in WhatsNew.all { XCTAssertTrue((1...3).contains(release.features.count)) }
    }
}
