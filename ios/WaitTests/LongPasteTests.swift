import XCTest
@testable import Wait

/// C5: a long paste goes in parts that each fit, cut at a sensible place, nothing lost.
final class LongPasteTests: XCTestCase {
    func testShortTextIsOnePart() {
        XCTAssertEqual(LongPaste.parts("Dentist Friday at 3", limit: 4000), ["Dentist Friday at 3"])
    }

    func testCutsAtAParagraphAndKeepsEverything() {
        let first = String(repeating: "a", count: 300)
        let second = String(repeating: "b", count: 300)
        let parts = LongPaste.parts("\(first)\n\n\(second)", limit: 400)
        XCTAssertEqual(parts, [first, second])
    }

    func testCutsAtASentenceWhenThereIsNoParagraph() {
        let sentence = String(repeating: "word ", count: 50) + "end. "
        let text = String(repeating: sentence, count: 4)
        let parts = LongPaste.parts(text, limit: 600)
        XCTAssertTrue(parts.allSatisfy { $0.count <= 600 })
        XCTAssertTrue(parts.dropLast().allSatisfy { $0.hasSuffix("end.") })
        XCTAssertEqual(parts.joined(separator: " ").filter { !$0.isWhitespace }, text.filter { !$0.isWhitespace })
    }

    func testTooManyPartsDoesntFit() {
        XCTAssertFalse(LongPaste.fits(String(repeating: "x ", count: 3000), limit: 1000))
        XCTAssertTrue(LongPaste.fits(String(repeating: "x ", count: 1000), limit: 1000))
    }
}
