import XCTest
@testable import Wait

/// "A new wait. is ready": once per newer TestFlight build, never nagging.
final class UpdateNoticeTests: XCTestCase {
    func testOnlyANewerTestFlightBuild() {
        XCTAssertEqual(UpdateNotice.newer(current: 13, latest: 14, source: .testFlight), 14)
        XCTAssertNil(UpdateNotice.newer(current: 14, latest: 14, source: .testFlight))
        XCTAssertNil(UpdateNotice.newer(current: 15, latest: 14, source: .testFlight))
        XCTAssertNil(UpdateNotice.newer(current: 13, latest: nil, source: .testFlight))
        XCTAssertNil(UpdateNotice.newer(current: 13, latest: 14, source: .xcode))
        XCTAssertNil(UpdateNotice.newer(current: 13, latest: 14, source: .appStore))
    }

    func testLaterHidesItUntilTheNextBuild() {
        XCTAssertTrue(UpdateNotice.popsUp(current: 13, latest: 14, source: .testFlight, dismissed: nil))
        XCTAssertFalse(UpdateNotice.popsUp(current: 13, latest: 14, source: .testFlight, dismissed: 14))
        XCTAssertTrue(UpdateNotice.popsUp(current: 13, latest: 15, source: .testFlight, dismissed: 14))
        XCTAssertFalse(UpdateNotice.popsUp(current: 15, latest: 15, source: .testFlight, dismissed: nil))
    }

    func testAsksTheServerAtMostHourly() {
        let now = Date()
        XCTAssertTrue(UpdateNotice.shouldCheck(lastChecked: nil, now: now))
        XCTAssertFalse(UpdateNotice.shouldCheck(lastChecked: now.addingTimeInterval(-60), now: now))
        XCTAssertTrue(UpdateNotice.shouldCheck(lastChecked: now.addingTimeInterval(-3601), now: now))
        // The clock went back: check again.
        XCTAssertTrue(UpdateNotice.shouldCheck(lastChecked: now.addingTimeInterval(600), now: now))
    }

    func testBuildNumber() {
        XCTAssertEqual(UpdateNotice.build(from: ["CFBundleVersion": "13"]), 13)
        XCTAssertEqual(UpdateNotice.build(from: [:]), 0)
    }

    func testOpensWaitsPageWhenThereIsALink() {
        XCTAssertEqual(UpdateNotice.testFlightURL(link: "https://testflight.apple.com/join/ABC").absoluteString,
                       "https://testflight.apple.com/join/ABC")
        XCTAssertEqual(UpdateNotice.testFlightURL(link: "https://example.com").absoluteString, "itms-beta://")
        XCTAssertEqual(UpdateNotice.testFlightURL(link: nil).absoluteString, "itms-beta://")
    }
}
