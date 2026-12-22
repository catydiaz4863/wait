import XCTest
@testable import Wait

/// Shared lists (54): each person's own rating, the average, comments.
final class SharedRatingsTests: XCTestCase {
    private let stars = RatingScale(id: "stars", name: "Rating", style: .stars)

    func testEveryonesOwnRowCountsOverTheThing() {
        var book = ListEntry(listId: "club", text: "Piranesi")
        // From before: an old copy of Angel's rating on the thing itself.
        book.ratings = ["angel": ["stars": 2], "maya": ["stars": 4]]
        var angel = ListRating(listId: "club", entryId: book.id, by: "angel", scores: ["stars": 5])
        angel.updatedAt = Date(timeIntervalSince1970: 100)
        var ale = ListRating(listId: "club", entryId: book.id, by: "ale", scores: ["stars": 3])
        var maya = ListRating(listId: "club", entryId: book.id, by: "maya", scores: ["stars": 4])
        maya.deletedAt = Date()  // Maya took hers back
        ale.updatedAt = Date(timeIntervalSince1970: 200)

        let merged = ItemStore.withRatings([book], [angel, ale, maya])[0]
        XCTAssertEqual(merged.ratings, ["angel": ["stars": 5], "ale": ["stars": 3]])
        XCTAssertEqual(merged.ratedAt, Date(timeIntervalSince1970: 200))
        // Other things are left alone.
        let other = ListEntry(listId: "club", text: "Circe")
        XCTAssertEqual(ItemStore.withRatings([other], [angel])[0], other)
    }

    func testAverageAndWhoRatedMeFirst() {
        var book = ListEntry(listId: "club", text: "Piranesi")
        book.ratings = ["sam": ["stars": 4], "cat": ["stars": 5], "angel": ["stars": 4]]
        let average = ListItems.average(book, scales: [stars], me: "cat")
        XCTAssertEqual(average?.text, "⭐ 4.3")
        XCTAssertEqual(average?.people, ["cat", "angel", "sam"])

        book.ratings = ["sam": ["stars": 4], "cat": ["stars": 4]]
        XCTAssertEqual(ListItems.average(book, scales: [stars], me: "cat")?.text, "⭐ 4")

        let ten = RatingScale(id: "ten", name: "Score", style: .ten)
        book.ratings = ["sam": ["ten": 7], "cat": ["ten": 8]]
        XCTAssertEqual(ListItems.average(book, scales: [ten], me: "cat")?.text, "7.5/10")

        // Votes aren't an average; nothing rated is nothing to show.
        let votes = RatingScale(id: "v", name: "Want to", style: .votes)
        XCTAssertNil(ListItems.average(book, scales: [votes], me: "cat"))
        XCTAssertNil(ListItems.average(ListEntry(listId: "club", text: "New"), scales: [stars], me: "cat"))
    }

    func testOnMyOwnListARatingStaysOnTheThing() throws {
        let store = ItemStore(database: try AppDatabase.empty())
        store.personKey = "cat"
        let list = store.createList(name: "Movies", kind: .ideas)
        let dune = try XCTUnwrap(store.addEntry("Dune", to: list))
        store.setMyRatings(dune, ["stars": 5])
        XCTAssertEqual(store.entries.first?.ratings, ["cat": ["stars": 5]])
        XCTAssertTrue(store.ratingRows.isEmpty)
        store.setMyRatings(dune, [:])
        XCTAssertNil(store.entries.first?.ratings)
    }

    func testCommentsAreShortAndOnlyMineToDelete() throws {
        let store = ItemStore(database: try AppDatabase.empty())
        store.personKey = "cat"
        let list = store.createList(name: "Book club", kind: .ideas)
        let book = try XCTUnwrap(store.addEntry("Piranesi", to: list))
        store.addComment("  The ending got me  ", on: book)
        store.addComment("   ", on: book)
        XCTAssertEqual(store.comments(on: book).map(\.text), ["The ending got me"])
        XCTAssertTrue(store.comments(on: book)[0].id.hasPrefix("m-cat-"))

        let long = ListComment(listId: list.id, entryId: book.id, by: "angel", text: String(repeating: "a", count: 900))
        XCTAssertEqual(long.text.count, ListComment.maxLength)
        store.deleteComment(long)  // not mine: nothing happens
        store.deleteComment(store.comments(on: book)[0])
        XCTAssertTrue(store.comments(on: book).isEmpty)
    }

    func testAgoIsShort() {
        let now = Date()
        XCTAssertEqual(ThingCard.ago(now, now: now), "now")
        XCTAssertEqual(ThingCard.ago(now.addingTimeInterval(-300), now: now), "5m")
        XCTAssertEqual(ThingCard.ago(now.addingTimeInterval(-7200), now: now), "2h")
        XCTAssertEqual(ThingCard.ago(now.addingTimeInterval(-2 * 86_400), now: now), "2d")
    }
}
