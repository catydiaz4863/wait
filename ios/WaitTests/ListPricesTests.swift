import XCTest
@testable import Wait

/// 💲 Price (59): typed prices add up in cents; the budget stays on this phone.
final class ListPricesTests: XCTestCase {
    func testParsesWhatPeopleType() {
        XCTAssertEqual(ListPrices.parse("$24"), 2400)
        XCTAssertEqual(ListPrices.parse("24.50"), 2450)
        XCTAssertEqual(ListPrices.parse("1,200"), 120_000)
        XCTAssertEqual(ListPrices.parse("9,99"), 999)
        XCTAssertEqual(ListPrices.parse(" $ 5 "), 500)
        XCTAssertNil(ListPrices.parse(""))
        XCTAssertNil(ListPrices.parse("cheap"))
    }

    func testShowsWholeAmountsWithoutCents() {
        let us = Locale(identifier: "en_US")
        XCTAssertEqual(ListPrices.text(2400, locale: us), "$24")
        XCTAssertEqual(ListPrices.text(2450, locale: us), "$24.50")
    }

    func testTotalCountsWhatsOnTheList() {
        var candle = ListEntry(listId: "l", text: "Candle"); candle.price = 2400
        var tickets = ListEntry(listId: "l", text: "Tickets"); tickets.price = 9000; tickets.isDone = true
        var eggs = ListEntry(listId: "l", text: "Eggs"); eggs.priceGuess = 800
        let book = ListEntry(listId: "l", text: "Book")
        var gone = ListEntry(listId: "l", text: "Gone"); gone.price = 100; gone.deletedAt = Date()
        let kept = ListPrices.total([candle, tickets, eggs, book, gone], keepsDone: true)
        XCTAssertEqual(kept, .init(typed: 11_400, guessed: 800, priced: 2, missing: 1))
        XCTAssertEqual(kept.all, 12_200)
        // A list that clears what's done doesn't count what was got.
        XCTAssertEqual(ListPrices.total([candle, tickets], keepsDone: false).typed, 2400)
    }

    func testStillJustIdeas() {
        let stages = [ListStage(id: "idea", name: "Idea"), ListStage(id: "bought", name: "Bought"),
                      ListStage(id: "given", name: "Given", finished: true)]
        func gift(_ who: String, _ stage: String) -> ListEntry {
            var e = ListEntry(listId: "l", text: "Gift"); e.forWho = who; e.stage = stage; return e
        }
        let entries = [gift("Maya", "idea"), gift("Maya", "bought"), gift("Mom", "idea"), gift("Dad", "given"), gift("leo", "idea")]
        XCTAssertEqual(ListPrices.stillIdeas(entries, stages: stages), ["Mom", "leo"])
        XCTAssertEqual(ListPrices.stillIdeas(entries, stages: []), [])
    }

    func testBudgetStaysOnThisPhone() {
        let defaults = UserDefaults(suiteName: "ListPricesTests")!
        defaults.removePersistentDomain(forName: "ListPricesTests")
        XCTAssertNil(ListBudget.cents(for: "l", defaults))
        ListBudget.set(30_000, for: "l", defaults)
        XCTAssertEqual(ListBudget.cents(for: "l", defaults), 30_000)
        ListBudget.set(nil, for: "l", defaults)
        XCTAssertNil(ListBudget.cents(for: "l", defaults))
    }
}

/// ✨ Estimate the rest (59.5): only names go out, guesses land on the right things.
@MainActor
final class ListEstimateTests: XCTestCase {
    func testSendsOnlyUnpricedNames() {
        var priced = ListEntry(listId: "l", text: "Candle"); priced.price = 2400
        var guessed = ListEntry(listId: "l", text: "Eggs"); guessed.priceGuess = 500
        var chiles = ListEntry(listId: "l", text: "Ancho chiles"); chiles.quantity = 2; chiles.note = "the big ones"
        let tortillas = ListEntry(listId: "l", text: "Tortillas")
        let asked = ListEstimate.toAsk([priced, guessed, chiles, tortillas], keepsDone: false)
        XCTAssertEqual(asked.map(\.text), ["Ancho chiles", "Tortillas"])
        let body = ListEstimate.body(asked, currency: "usd")
        XCTAssertEqual(body["currency"] as? String, "USD")
        let things = body["things"] as? [[String: Any]] ?? []
        XCTAssertEqual(things.count, 2)
        XCTAssertEqual(things[0]["text"] as? String, "Ancho chiles")
        XCTAssertEqual(things[0]["quantity"] as? Int, 2)
        XCTAssertEqual(Set(things[0].keys), ["ref", "text", "quantity"])  // no note
        let changed = ListEstimate.apply([.init(ref: "e2", cents: 400), .init(ref: "e9", cents: 1)], to: asked)
        XCTAssertEqual(changed.map(\.text), ["Tortillas"])
        XCTAssertEqual(changed.first?.priceGuess, 400)
    }
}
