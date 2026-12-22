import XCTest
@testable import Wait

/// Make your own fields (53).
final class OwnFieldsTests: XCTestCase {
    private let author = OwnField(id: "a", name: "Author", emoji: "✍️")
    private let format = OwnField(id: "f", name: "Format", kind: .pickOne, choices: ["Hardcover", "Kindle"])
    private let signed = OwnField(id: "s", name: "Signed copy?", kind: .yesNo)
    private let pages = OwnField(id: "p", name: "Pages", kind: .number)

    func testValuesReadQuietlyInARow() {
        XCTAssertEqual(author.label, "✍️ Author")
        XCTAssertEqual(format.label, "🔘 Format")
        XCTAssertEqual(author.display("Susanna Clarke"), "Susanna Clarke")
        XCTAssertEqual(pages.display("476"), "476 pages")
        XCTAssertEqual(OwnField(name: "Price", kind: .money).display("18.99"), "$18.99")
        XCTAssertEqual(signed.display(OwnField.yes), "✅ Signed copy")
        XCTAssertNil(signed.display(""))
        XCTAssertNil(author.display("   "))
        XCTAssertNil(OwnField(name: "Finished", kind: .date).display("not a day"))
        XCTAssertNotNil(OwnField(name: "Finished", kind: .date).display("2026-12-03"))

        var piranesi = ListEntry(listId: "l", text: "Piranesi")
        piranesi.fieldValues = ["a": "Susanna Clarke", "f": "Kindle", "p": "272"]
        XCTAssertEqual(ListItems.ownLine(piranesi, fields: [author, format, signed, pages]),
                       ["Susanna Clarke", "Kindle", "272 pages"])
    }

    func testDaysAreTheSameOnEveryPhone() {
        let day = OwnField.day("2026-12-03")!
        XCTAssertEqual(OwnField.day(day), "2026-12-03")
    }

    func testPickOneAndYesNoAreFilters() {
        var one = ListEntry(listId: "l", text: "Piranesi")
        one.fieldValues = ["f": "Kindle", "s": OwnField.yes]
        var two = ListEntry(listId: "l", text: "Circe")
        two.fieldValues = ["f": "Hardcover"]
        let three = ListEntry(listId: "l", text: "Dune")
        let all = [one, two, three]
        func names(_ values: [String: Set<String>], query: String = "") -> [String] {
            ListItems.filtered(all, query: query, show: .all, tags: [], order: .usual, scales: [], values: values).map(\.text)
        }
        XCTAssertEqual(names([:]), ["Piranesi", "Circe", "Dune"])
        XCTAssertEqual(names(["f": ["Kindle"]]), ["Piranesi"])
        // Either choice in one field; both fields together.
        XCTAssertEqual(names(["f": ["Kindle", "Hardcover"]]), ["Piranesi", "Circe"])
        XCTAssertEqual(names(["f": ["Kindle", "Hardcover"], "s": [OwnField.yes]]), ["Piranesi"])
        // Search finds what's in my own fields too.
        XCTAssertEqual(names([:], query: "hardcover"), ["Circe"])

        let fields = ListAddOns(own: [author, format, signed, OwnField(id: "x", name: "Gone", kind: .yesNo, removed: true)])
        XCTAssertEqual(fields.filterFields.map(\.id), ["f", "s"])
        XCTAssertEqual(fields.liveOwn.map(\.id), ["a", "f", "s"])
    }

    func testRemovingAFieldKeepsWhatWasTyped() {
        // Saving with only Author showing: Format's value stays, an emptied Author goes.
        let kept = ListItems.merged(["a": "Ann", "f": "Kindle"], ["a": "  "], fields: [author])
        XCTAssertEqual(kept, ["f": "Kindle"])
        XCTAssertNil(ListItems.merged(nil, ["a": ""], fields: [author]))
        XCTAssertEqual(ListItems.merged(nil, ["a": " Ann "], fields: [author]), ["a": "Ann"])
    }

    func testOlderAndNewerListsStillOpen() throws {
        // From before own fields: nothing to add.
        let old = try JSONDecoder().decode(ListAddOns.self, from: Data(#"{"ratings":[],"link":true}"#.utf8))
        XCTAssertTrue(old.own.isEmpty)
        XCTAssertTrue(old.link)
        // A kind from a newer app is a text box here.
        let newer = try JSONDecoder().decode(ListAddOns.self, from: Data(
            #"{"own":[{"id":"z","name":"Where","kind":"someday"}]}"#.utf8))
        XCTAssertEqual(newer.own.first?.kind, .text)
        XCTAssertEqual(newer.own.first?.removed, false)
        // Round trip.
        let fields = ListAddOns(own: [format, signed])
        XCTAssertEqual(try JSONDecoder().decode(ListAddOns.self, from: JSONEncoder().encode(fields)), fields)
    }

    func testYourOwnRatingCanBeLaughs() throws {
        let laughs = RatingScale.Look.own.first { $0.chip == "😂" }!
        let scale = RatingScale(name: "Funny", style: laughs.style, emoji: laughs.emoji)
        XCTAssertEqual(scale.text(2), "😂😂")
        XCTAssertEqual(scale.text(9), "😂😂😂")
        XCTAssertTrue(laughs.matches(scale))
        XCTAssertFalse(RatingScale.Look.all.first { $0.style == .hearts && $0.emoji == nil }!.matches(scale))
        XCTAssertEqual(RatingScale(name: "Rating", style: .stars).text(4), "⭐⭐⭐⭐")
        // Own ratings never offer votes or yes / no.
        XCTAssertFalse(RatingScale.Look.own.contains { $0.style == .votes || $0.style == .yesNo })
    }

    func testBooksShortcutHasAuthor() {
        let books = ListStarter.all.first { $0.name == "Books" }
        XCTAssertEqual(books?.addOns.own.map(\.label), ["✍️ Author"])
        XCTAssertEqual(books?.addOns.hasRatings, true)
        XCTAssertEqual(books?.keepsDone, true)
    }
}
