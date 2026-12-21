import XCTest
@testable import Wait

/// What a list is for (50): picked, never guessed. It decides what happens when
/// something's done and which add-ons are offered; switching never loses anything.
final class ListPurposeTests: XCTestCase {
    private let taste = RatingScale(id: "taste", name: "Taste", style: .stars)

    func testEachPurposeOnlyOffersWhatFits() {
        var list = ItemList(name: "Ideas for vision board", kind: .places)
        list.addOns = ListAddOns(ratings: [taste], place: true, claims: true)

        // Not picked yet: works like before, and nobody can "get" anything.
        XCTAssertNil(list.purpose)
        XCTAssertTrue(list.needsPurpose)
        XCTAssertFalse(list.features.claims)
        XCTAssertEqual(list.type, .keep)

        list.purpose = .keep
        XCTAssertFalse(list.features.claims)
        XCTAssertEqual(list.features.ratings, [taste])
        XCTAssertEqual(list.badge, "📒")

        list.purpose = .get
        XCTAssertTrue(list.features.claims)
        XCTAssertTrue(list.features.ratings.isEmpty)
        XCTAssertEqual(list.type, .gone)
        // Hidden, not lost.
        XCTAssertEqual(list.addOns?.ratings, [taste])
    }

    func testPickingAPurposeKeepsEverything() throws {
        let store = ItemStore(database: try AppDatabase.empty())
        store.personKey = "cat"
        let movies = store.createList(name: "Movies", kind: .ideas, purpose: .keep,
                                      addOns: ListAddOns(ratings: [taste], tags: true))
        XCTAssertEqual(movies.purposeBy, "cat")
        let dune = try XCTUnwrap(store.addEntry("Dune", to: movies))
        store.toggle(dune)

        store.setPurpose(.get, of: movies, addOns: ListAddOns(quantity: true))
        var after = try XCTUnwrap(store.lists.first { $0.id == movies.id })
        XCTAssertEqual(after.purpose, .get)
        XCTAssertEqual(after.style, .gone)
        XCTAssertTrue(after.features.quantity)
        XCTAssertFalse(after.features.tags)
        XCTAssertEqual(after.addOns?.ratings, [taste])
        XCTAssertEqual(store.entries(in: after).map(\.text), ["Dune"])

        store.setPurpose(.keep, of: after)
        after = try XCTUnwrap(store.lists.first { $0.id == movies.id })
        XCTAssertEqual(after.features.ratings, [taste])
        XCTAssertTrue(store.entries(in: after)[0].isDone)
    }

    func testOldListsStartWithOnlyWhatTheyUse() {
        let list = ItemList(name: "Groceries", kind: .shopping)
        var eggs = ListEntry(listId: list.id, text: "Eggs")
        eggs.quantity = 2
        let milk = ListEntry(listId: list.id, text: "Milk")
        let start = ListPurpose.startingAddOns(list, entries: [eggs, milk], for: .get)
        XCTAssertTrue(start.addOns.quantity)
        XCTAssertFalse(start.addOns.claims)
        XCTAssertFalse(start.addOns.place)
        XCTAssertEqual(start.why[.quantity], "1 thing has more than 1")

        // A plain old list had 📍 Place on by default; with no addresses it starts off.
        let stuff = ItemList(name: "Stuff")
        XCTAssertTrue(stuff.features.place)
        XCTAssertFalse(ListPurpose.startingAddOns(stuff, entries: [milk], for: .todo).addOns.place)

        var cafe = ListEntry(listId: stuff.id, text: "Bagel Barn")
        cafe.place = Place(name: "Bagel Barn", address: "88 Oak Ave", latitude: 1, longitude: 2)
        let places = ListPurpose.startingAddOns(stuff, entries: [cafe, milk], for: .keep)
        XCTAssertTrue(places.addOns.place)
        XCTAssertEqual(places.why[.place], "1 thing has an address")
    }

    func testTheSheetSaysWhatWillHappen() {
        var groceries = ItemList(name: "Groceries", kind: .shopping)
        let toKeep = ListPurpose.changes(groceries, to: .keep, done: 7, hasClaims: false)
        XCTAssertEqual(toKeep.first, "✓ Your 7 checked things show under “Done”")
        XCTAssertTrue(toKeep.contains("⭐ Ratings can be turned on"))
        XCTAssertEqual(toKeep.last, "🗑 Nothing is deleted")

        groceries.purpose = .keep
        groceries.addOns = ListAddOns(ratings: [taste])
        let toGet = ListPurpose.changes(groceries, to: .get, done: 3, hasClaims: true)
        XCTAssertTrue(toGet[0].contains("the 3 done now are tucked under “3 checked off”"))
        XCTAssertTrue(toGet.contains { $0.hasPrefix("💤 Hidden, not lost: ⭐ Ratings") })
        XCTAssertFalse(toGet.contains { $0.contains("🙋 Who's getting it,") })
    }

    func testOthersSeeWhoPickedItForAWeek() {
        var list = ItemList(name: "Groceries")
        list.purpose = .get
        list.purposeBy = "angel"
        list.purposeAt = TestClock.now
        let names = ["angel": "Angel"]
        XCTAssertEqual(ListPurpose.setByLine(list, me: "cat", name: { names[$0] }, now: TestClock.now),
                       "Angel set this to 🛒 To get")
        XCTAssertNil(ListPurpose.setByLine(list, me: "angel", name: { names[$0] }, now: TestClock.now))
        XCTAssertNil(ListPurpose.setByLine(list, me: "cat", name: { names[$0] },
                                           now: TestClock.now.addingTimeInterval(8 * 86_400)))
    }

    func testPurposeTravelsWithASharedList() {
        var list = ItemList(name: "Groceries", kind: .shopping)
        list.purpose = .get
        list.purposeBy = "angel"
        var copy = ItemList(name: "Groceries", kind: .shopping)
        SharedList(list).apply(to: &copy)
        XCTAssertEqual(copy.purpose, .get)
        XCTAssertEqual(copy.purposeBy, "angel")

        var older = SharedList(list)
        older.purpose = nil  // from an app before purposes
        older.apply(to: &copy)
        XCTAssertEqual(copy.purpose, .get)
    }

    func testUndoBringsBackADeletedList() throws {
        let store = ItemStore(database: try AppDatabase.empty())
        let books = store.createList(name: "Books", purpose: .keep)
        store.addEntry("Piranesi", to: books)
        let stamp = store.delete(books)
        XCTAssertTrue(store.lists.isEmpty)
        XCTAssertTrue(store.entries.isEmpty)

        store.restore(books.id, deletedAt: stamp)
        XCTAssertEqual(store.lists.map(\.name), ["Books"])
        XCTAssertEqual(store.entries.map(\.text), ["Piranesi"])
    }

    func testBlankListsGetAFittingKindAndTemplatesFitTheirPurpose() {
        XCTAssertEqual(ItemList.Purpose.get.blankKind, .shopping)
        XCTAssertEqual(ItemList.Purpose.keep.blankKind, .ideas)
        for starter in ListStarter.all {
            for addOn in ListAddOns.AddOn.allCases where starter.addOns.has(addOn) {
                XCTAssertTrue(starter.purpose.offers.contains(addOn), "\(starter.name): \(addOn)")
            }
        }
        XCTAssertFalse(ItemList.Purpose.keep.offers.contains(.claims))
        XCTAssertTrue(ItemList.Purpose.get.offers.contains(.claims))
    }
}
