import XCTest
@testable import Wait

final class ListAddOnsTests: XCTestCase {
    private let taste = RatingScale(id: "taste", name: "Taste", style: .stars)
    private let price = RatingScale(id: "price", name: "Price", style: .money)
    private let vote = RatingScale(id: "vote", name: "Want to", style: .votes)

    // MARK: Ratings (48.5, 48.6)

    func testEachPersonRatesOnTheirOwn() {
        var ratings = ListItems.rated(nil, scale: taste, value: 4, person: "me1")
        ratings = ListItems.rated(ratings, scale: price, value: 9, person: "me1")  // capped at 3
        ratings = ListItems.rated(ratings, scale: taste, value: 5, person: "angel")
        XCTAssertEqual(ratings?["me1"], ["taste": 4, "price": 3])
        XCTAssertEqual(ratings?["angel"], ["taste": 5])

        ratings = ListItems.rated(ratings, scale: taste, value: nil, person: "angel")
        XCTAssertNil(ratings?["angel"])
        XCTAssertNil(ListItems.rated(["a": ["taste": 2]], scale: taste, value: 0, person: "a"))
    }

    func testMyRatingsFromBeforeISignedInStillCount() {
        XCTAssertEqual(ListItems.mine(["me": ["taste": 3]], me: "acct"), ["taste": 3])
        XCTAssertEqual(ListItems.mine(["acct": ["taste": 5], "me": ["taste": 3]], me: "acct"), ["taste": 5])
        XCTAssertEqual(ListItems.myKey(account: nil), "me")
    }

    func testLinesShowMeFirstThenOthers() {
        var entry = ListEntry(listId: "l", text: "Marlowe's")
        entry.ratings = ["zoe": ["taste": 3], "acct": ["taste": 5, "price": 2, "vote": 1], "angel": ["taste": 4]]
        let names = ["zoe": "Zoe", "angel": "Angel"]
        let lines = ListItems.lines(entry, scales: [taste, price, vote], me: "acct") { names[$0] ?? "?" }
        XCTAssertEqual(lines.map(\.who), ["You", "Angel", "Zoe"])
        XCTAssertEqual(lines[0].text, "⭐⭐⭐⭐⭐ 💲💲")
        XCTAssertEqual(lines[1].text, "⭐⭐⭐⭐")
    }

    func testStyleWords() {
        XCTAssertEqual(RatingScale.Style.ten.text(8), "8/10")
        XCTAssertEqual(RatingScale.Style.yesNo.text(2), "Maybe")
        XCTAssertEqual(RatingScale.Style.hearts.text(7), "❤️❤️❤️")
        XCTAssertEqual(RatingScale.Style.votes.text(1), "👍")
    }

    // MARK: Filters (48.5)

    private func entries() -> [ListEntry] {
        var a = ListEntry(listId: "l", text: "Marlowe's", note: "brunch")
        a.isDone = true
        a.tags = ["Date night", "brunch"]
        a.ratings = ["me": ["taste": 5], "angel": ["taste": 4]]
        var b = ListEntry(listId: "l", text: "Ramen Kiko")
        b.isDone = true
        b.tags = ["quick"]
        b.ratings = ["me": ["taste": 2], "angel": ["vote": 1], "zoe": ["vote": 1]]
        var c = ListEntry(listId: "l", text: "Bar Luce")
        c.tags = ["date night"]
        c.ratings = ["me": ["vote": 1]]
        return [a, b, c]
    }

    func testDoneWantToTagsAndSearch() {
        let all = entries()
        let scales = [taste, vote]
        func names(_ show: ListItems.Show = .all, _ tags: Set<String> = [], _ q: String = "",
                   _ order: ListItems.Order = .usual) -> [String] {
            ListItems.filtered(all, query: q, show: show, tags: tags, order: order, scales: scales).map(\.text)
        }
        XCTAssertEqual(names(.done), ["Marlowe's", "Ramen Kiko"])
        XCTAssertEqual(names(.wantTo), ["Bar Luce"])
        XCTAssertEqual(names(.all, ["DATE NIGHT"]), ["Marlowe's", "Bar Luce"])
        XCTAssertEqual(names(.all, ["date night", "brunch"]), ["Marlowe's"])
        XCTAssertEqual(names(.all, [], "BRUNCH"), ["Marlowe's"])  // note and tag
        XCTAssertEqual(names(.all, [], "ramen"), ["Ramen Kiko"])
        XCTAssertEqual(names(.all, [], "", .topRated), ["Marlowe's", "Ramen Kiko", "Bar Luce"])
        XCTAssertEqual(names(.all, [], "", .mostVotes), ["Ramen Kiko", "Bar Luce", "Marlowe's"])
    }

    func testTagsAreCountedAndCleaned() {
        XCTAssertEqual(ListItems.allTags(entries()), ["Date night", "brunch", "quick"])
        XCTAssertEqual(ListItems.tags(from: " date night, quick,, #Quick\nbrunch "), ["date night", "quick", "brunch"])
    }

    func testLinksAndQuantity() {
        XCTAssertEqual(ListItems.host("https://www.tiktok.com/@x/123"), "tiktok.com")
        XCTAssertEqual(ListItems.host("etsy.com/listing/9"), "etsy.com")
        XCTAssertNil(ListItems.host("not a link"))
        XCTAssertEqual(ListItems.url("etsy.com/listing/9")?.absoluteString, "https://etsy.com/listing/9")

        var eggs = ListEntry(listId: "l", text: "Eggs")
        eggs.quantity = 2
        XCTAssertEqual(ListItems.title(eggs, quantity: true), "Eggs × 2")
        XCTAssertEqual(ListItems.title(eggs, quantity: false), "Eggs")
    }

    // MARK: Add-ons and templates (48.2, 48.3)

    func testOldListsKeepWorkingAndNewerAddOnsDecode() throws {
        XCTAssertEqual(ItemList(name: "Restaurants", kind: .places).features.place, true)
        XCTAssertEqual(ItemList(name: "Groceries", kind: .shopping).features.place, false)
        let json = #"{"ratings":[{"id":"a","name":"A","style":"stars"},{"id":"b","name":"B","style":"fire"},{"id":"c","name":"C","style":"money"},{"id":"d","name":"D","style":"hearts"}],"link":true,"stages":["idea","bought"]}"#
        let decoded = try JSONDecoder().decode(ListAddOns.self, from: Data(json.utf8))
        XCTAssertEqual(decoded.ratings.count, 3)
        XCTAssertTrue(decoded.link)
        XCTAssertFalse(decoded.tags)
    }

    func testTemplatesAreListsWithAddOnsOn() {
        XCTAssertTrue(ListStarter.all.allSatisfy { $0.addOns.ratings.count <= ListAddOns.maxRatings })
        let restaurants = ListStarter.all.first { $0.name == "Restaurants" }
        XCTAssertEqual(restaurants?.purpose, .keep)
        XCTAssertEqual(restaurants?.addOns.ratings.map(\.style), [.stars, .money, .hearts])
        XCTAssertEqual(ListStarter.all.first { $0.name == "Groceries" }?.purpose, .get)
        // Every template only turns on what its purpose offers.
        for starter in ListStarter.all {
            XCTAssertEqual(starter.addOns.masked(for: starter.purpose), starter.addOns, starter.name)
        }
    }

    func testAddOnsAreSharedWithTheListButStayOptional() {
        var list = ItemList(name: "Movies", kind: .ideas)
        list.addOns = ListAddOns(ratings: [taste], tags: true)
        var copy = ItemList(name: "Old name", kind: .ideas)
        SharedList(list).apply(to: &copy)
        XCTAssertEqual(copy.addOns, list.addOns)

        var older = SharedList(list)
        older.addOns = nil  // from an app before add-ons
        older.apply(to: &copy)
        XCTAssertEqual(copy.addOns, list.addOns)
    }

    // MARK: Store

    func testRatingVotingAndHowWasIt() throws {
        let store = ItemStore(database: try AppDatabase.empty())
        let list = store.createList(name: "Restaurants", kind: .places, purpose: .keep,
                                    addOns: ListAddOns(ratings: [taste, vote], tags: true))
        let luce = try XCTUnwrap(store.addEntry("Bar Luce", to: list, note: "Angel's pick"))
        let now = Date(timeIntervalSince1970: 1_800_000_000)

        store.rate(luce, vote, 1, as: "acct", now: now)
        var saved = try XCTUnwrap(store.entries.first { $0.id == luce.id })
        XCTAssertEqual(ListItems.votes(saved, scales: [taste, vote]), 1)
        XCTAssertFalse(saved.isDone)

        store.finish(saved, ratings: ["taste": 4, "vote": 1], together: true, note: "get the burrata", as: "acct", now: now)
        saved = try XCTUnwrap(store.entries.first { $0.id == luce.id })
        XCTAssertTrue(saved.isDone)
        XCTAssertEqual(saved.doneAt, now)
        XCTAssertEqual(saved.ratedAt, now)
        XCTAssertEqual(saved.ratings?["acct"], ["taste": 4, "vote": 1])
        XCTAssertEqual(saved.together, true)
        XCTAssertEqual(saved.note, "Angel's pick\nget the burrata")

        // Turning ratings off hides them; the ratings stay on the thing.
        store.setAddOns(ListAddOns(tags: true), of: try XCTUnwrap(store.lists.first { $0.id == list.id }))
        XCTAssertEqual(store.lists.first { $0.id == list.id }?.features.ratings, [])
        XCTAssertEqual(store.entries.first { $0.id == luce.id }?.ratings?["acct"]?["taste"], 4)
    }

    func testUpdateTidiesAddOnFields() throws {
        let store = ItemStore(database: try AppDatabase.empty())
        let list = store.createList(name: "Groceries", kind: .shopping)
        var eggs = try XCTUnwrap(store.addEntry("Eggs", to: list))
        eggs.quantity = 1
        eggs.tags = []
        eggs.link = "  "
        eggs.forWho = ""
        store.update(eggs)
        let saved = try XCTUnwrap(store.entries.first { $0.id == eggs.id })
        XCTAssertNil(saved.quantity)
        XCTAssertNil(saved.tags)
        XCTAssertNil(saved.link)
        XCTAssertNil(saved.forWho)
    }
}
