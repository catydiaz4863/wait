import XCTest
@testable import Wait

/// A1: an unfinished New form is kept for a day, then forgotten.
final class NewDraftTests: XCTestCase {
    private var defaults: UserDefaults!

    override func setUp() {
        defaults = UserDefaults(suiteName: "NewDraftTests")
        defaults.removePersistentDomain(forName: "NewDraftTests")
    }

    func testKeptForADay() {
        let now = TestClock.now
        NewDraft.keep(title: "  Dinner with Ana ", note: "", now: now, defaults)
        XCTAssertEqual(NewDraft.recent(now: now.addingTimeInterval(3600), defaults)?.title, "Dinner with Ana")
        XCTAssertNil(NewDraft.recent(now: now.addingTimeInterval(25 * 3600), defaults))
    }

    func testAnEmptyTitleClearsIt() {
        NewDraft.keep(title: "Dinner", note: "", now: TestClock.now, defaults)
        NewDraft.keep(title: " ", note: "x", now: TestClock.now, defaults)
        XCTAssertNil(NewDraft.recent(now: TestClock.now, defaults))
    }
}
