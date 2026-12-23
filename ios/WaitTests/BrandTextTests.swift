import SwiftUI
import XCTest
@testable import Wait

/// 56: "wait." in a sentence is the name, styled; nothing else is touched.
final class BrandTextTests: XCTestCase {
    func testSplitsOnlyOnTheName() {
        XCTAssertEqual(Text.brandParts("Add above, or tell wait. in the chat."), ["Add above, or tell ", " in the chat."])
        XCTAssertEqual(Text.brandParts("wait. can find you a time."), ["", " can find you a time."])
        XCTAssertEqual(Text.brandParts("Not copied to wait.'s servers."), ["Not copied to ", "'s servers."])
        XCTAssertEqual(Text.brandParts("Nothing here"), ["Nothing here"])
        // A word that only ends in "wait." stays as it is.
        XCTAssertEqual(Text.brandParts("I can't await. tell wait. now"), ["I can't await. tell ", " now"])
    }
}
