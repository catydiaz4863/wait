import XCTest
@testable import Wait

/// 57.1: a name first, so nobody shows up as "A friend".
final class NameStepTests: XCTestCase {
    func testWhenItAsks() {
        // Not signed in, or the profile isn't back yet: never.
        XCTAssertFalse(NameStep.needed(signedIn: false, setupDone: false, loaded: true, name: nil, stepDone: false))
        XCTAssertFalse(NameStep.needed(signedIn: true, setupDone: false, loaded: false, name: nil, stepDone: false))
        // No name: always, even someone set up long ago.
        XCTAssertTrue(NameStep.needed(signedIn: true, setupDone: true, loaded: true, name: nil, stepDone: true))
        XCTAssertTrue(NameStep.needed(signedIn: true, setupDone: true, loaded: true, name: "   ", stepDone: true))
        // New, with Apple's name: once, to check it and add a picture.
        XCTAssertTrue(NameStep.needed(signedIn: true, setupDone: false, loaded: true, name: "Cat", stepDone: false))
        XCTAssertFalse(NameStep.needed(signedIn: true, setupDone: false, loaded: true, name: "Cat", stepDone: true))
        // Set up before, with a name: not again.
        XCTAssertFalse(NameStep.needed(signedIn: true, setupDone: true, loaded: true, name: "Cat", stepDone: false))
    }

    func testNamesAreTrimmedAndShort() {
        XCTAssertEqual(NameStep.clean("  Cat \n"), "Cat")
        XCTAssertEqual(NameStep.clean(String(repeating: "a", count: 60)).count, 40)
    }
}
