import XCTest
@testable import Wait

/// Test notifications: what iPhone says about wait., and what to fix.
final class NotificationHealthTests: XCTestCase {
    private let allGood = NotificationHealth(
        permission: .allowed, sounds: true, banners: true, lockScreen: true,
        scheduledSummary: false, timeSensitive: true)

    func testAllGoodNeedsNoFixes() {
        XCTAssertTrue(allGood.fixes.isEmpty)
        XCTAssertTrue(allGood.rows.allSatisfy(\.isOK))
    }

    func testSoundsOff() {
        var health = allGood
        health.sounds = false
        XCTAssertEqual(health.fixes, ["Sounds are off for wait. Turn on Sounds."])
        XCTAssertEqual(health.rows.first { $0.title == "Sounds" }, .init(title: "Sounds", value: "Off", isOK: false))
    }

    func testScheduledSummaryIsAProblem() {
        var health = allGood
        health.scheduledSummary = true
        XCTAssertEqual(health.fixes.count, 1)
        XCTAssertTrue(health.fixes[0].contains("Scheduled Summary"))
        XCTAssertFalse(health.rows.first { $0.title == "Scheduled Summary" }!.isOK)
    }

    func testDeliveredQuietly() {
        var health = allGood
        health.permission = .quiet
        health.sounds = false
        XCTAssertEqual(health.fixes.count, 1, "one fix, not a separate sounds one")
        XCTAssertTrue(health.fixes[0].contains("Deliver Quietly"))
    }

    func testOffComesFirst() {
        var health = allGood
        health.permission = .off
        health.scheduledSummary = true
        XCTAssertTrue(health.fixes[0].contains("Allow Notifications"))
        XCTAssertEqual(health.fixes.count, 2)
    }

    func testOnlyNotificationCenter() {
        var health = allGood
        health.banners = false
        health.lockScreen = false
        XCTAssertTrue(health.fixes[0].contains("Notification Center"))
    }
}
