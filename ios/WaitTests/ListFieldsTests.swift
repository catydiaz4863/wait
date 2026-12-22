import XCTest
@testable import Wait

/// Lists, simple (51, 52 A): plain text first, fields when you want them, old lists move
/// over with no questions.
final class ListFieldsTests: XCTestCase {
    func testOldListsMoveOverWithOnlyWhatTheyUse() throws {
        let store = ItemStore(database: try AppDatabase.empty())
        // Lists from before fields: nil add-ons, nil style.
        var restaurants = ItemList(name: "Restaurants", kind: .places)
        restaurants.style = nil
        var groceries = ItemList(name: "Groceries", kind: .shopping)
        groceries.style = nil
        var stuff = ItemList(name: "Stuff")
        stuff.style = nil
        for list in [restaurants, groceries, stuff] { store.update(list) }
        restaurants = try XCTUnwrap(store.lists.first { $0.id == restaurants.id })

        var taco = try XCTUnwrap(store.addEntry("Taco spot", to: restaurants))
        taco.location = "the truck on 10th"
        taco.ratings = ["me": ["r": 4]]
        store.update(taco)
        var eggs = try XCTUnwrap(store.addEntry("Eggs", to: groceries))
        eggs.quantity = 2
        store.update(eggs)
        store.addEntry("Call the bank", to: stuff)

        store.moveOverLists()

        let movedRestaurants = try XCTUnwrap(store.lists.first { $0.id == restaurants.id })
        XCTAssertEqual(movedRestaurants.style, .keep)
        XCTAssertTrue(movedRestaurants.features.place)
        XCTAssertTrue(movedRestaurants.features.hasRatings)
        XCTAssertFalse(movedRestaurants.features.plan)  // never used: off
        XCTAssertFalse(movedRestaurants.features.link)

        let movedGroceries = try XCTUnwrap(store.lists.first { $0.id == groceries.id })
        XCTAssertEqual(movedGroceries.style, .gone)
        XCTAssertTrue(movedGroceries.features.quantity)
        XCTAssertEqual(movedGroceries.stores, [])  // the stores line stays

        let movedStuff = try XCTUnwrap(store.lists.first { $0.id == stuff.id })
        XCTAssertEqual(movedStuff.addOns, ListAddOns())  // a plain list
        XCTAssertFalse(movedStuff.features.place)

        // Once: lists with fields are never touched again.
        store.setFields(ListAddOns(link: true), keepsDone: true, popsUp: false, of: movedStuff)
        store.moveOverLists()
        XCTAssertEqual(store.lists.first { $0.id == stuff.id }?.addOns, ListAddOns(link: true))
    }

    func testPastedLinksAreLinksAndNamesAreNames() {
        XCTAssertNotNil(ListItems.pastedLink("https://www.tiktok.com/@cook/video/123"))
        XCTAssertNotNil(ListItems.pastedLink("www.example.com"))
        XCTAssertNotNil(ListItems.pastedLink("youtube.com/watch?v=abc"))
        XCTAssertNil(ListItems.pastedLink("Dr.Pepper"))
        XCTAssertNil(ListItems.pastedLink("Mr. Smith's tacos"))
        XCTAssertNil(ListItems.pastedLink("Eggs"))
    }

    func testWhereLineSaysItInMyWordsOrTheMaps() {
        var taco = ListEntry(listId: "l", text: "Hidden taco spot")
        XCTAssertNil(ListItems.whereLine(taco))
        taco.location = "the truck behind Shell"
        XCTAssertEqual(ListItems.whereLine(taco), "📍 the truck behind Shell")

        var spot = ListEntry(listId: "l", text: "Our anniversary spot")
        spot.place = Place(name: "Marlowe's", address: "210 Main St", latitude: 0, longitude: 0)
        XCTAssertEqual(ListItems.whereLine(spot), "📍 Marlowe's · 210 Main St")
        spot.text = "Marlowe's"
        XCTAssertEqual(ListItems.whereLine(spot), "📍 210 Main St")
    }

    func testStoresLineIsMineToTurnOff() {
        var groceries = ItemList(name: "Groceries", kind: .shopping)
        groceries.stores = nil
        XCTAssertFalse(groceries.popsUpAtStores(mine: true))
        // On a friend's grocery list I always get to pick my own stores.
        XCTAssertTrue(groceries.popsUpAtStores(mine: false))
        var books = ItemList(name: "Books")
        XCTAssertFalse(books.popsUpAtStores(mine: false))
        books.stores = []
        XCTAssertTrue(books.popsUpAtStores(mine: true))
    }
}
