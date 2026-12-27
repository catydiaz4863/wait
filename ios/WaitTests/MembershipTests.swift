import XCTest
@testable import Wait

@MainActor
final class MembershipTests: XCTestCase {
    private func membership(_ json: String?) -> Membership {
        let defaults = UserDefaults(suiteName: "MembershipTests-\(UUID().uuidString)")!
        if let json { defaults.set(Data(json.utf8), forKey: "membership.status") }
        return Membership(defaults: defaults)
    }

    func testEverythingStaysOpenUntilTheBackendHasAnswered() {
        let unknown = membership(nil)
        XCTAssertTrue(unknown.hasPlus)
        XCTAssertTrue(unknown.hasPictures)
        XCTAssertFalse(unknown.isComp)
    }

    func testEachTierUnlocksItsExtras() {
        let free = membership(#"{"tier":"free","why":"free"}"#)
        XCTAssertFalse(free.hasPlus)
        XCTAssertFalse(free.hasPictures)

        let plus = membership(#"{"tier":"plus","why":"subscription","until":"2027-03-01T00:00:00.000Z"}"#)
        XCTAssertTrue(plus.hasPlus)
        XCTAssertFalse(plus.hasPictures)
        XCTAssertNotNil(plus.untilText)

        let comp = membership(#"{"tier":"photos","why":"comp"}"#)
        XCTAssertTrue(comp.hasPictures)
        XCTAssertTrue(comp.isComp)
    }

    func testBetaTestersSeeWhenTheirFreeTimeEnds() {
        let beta = membership(#"{"tier":"photos","why":"beta","until":"2027-07-15T00:00:00.000Z"}"#)
        XCTAssertEqual(beta.untilText?.hasPrefix("Free for beta testers until"), true)
    }

    func testProductIdsMatchTheBackend() {
        XCTAssertEqual(Membership.productIds, [
            "com.waitplanner.wait.plus.monthly", "com.waitplanner.wait.plus.yearly",
            "com.waitplanner.wait.photos.monthly", "com.waitplanner.wait.photos.yearly",
        ])
    }
}
