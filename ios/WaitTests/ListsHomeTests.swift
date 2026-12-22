import XCTest
@testable import Wait

final class ListsHomeTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private var calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "America/Chicago")!
        c.locale = Locale(identifier: "en_US")
        return c
    }()

    private func list(_ name: String, kind: ItemList.Kind = .general, daysAgo: Double = 0,
                      pinnedDaysAgo: Double? = nil) -> ItemList {
        var list = ItemList(name: name, kind: kind)
        list.createdAt = now.addingTimeInterval(-daysAgo * 86_400)
        list.pinnedAt = pinnedDaysAgo.map { now.addingTimeInterval(-$0 * 86_400) }
        return list
    }

    // MARK: Keep what's done (51)

    func testOldListsKeepWhatTheyDidUntilMovedOver() {
        XCTAssertEqual(list("Restaurants", kind: .places).type, .keep)
        XCTAssertEqual(list("Gift ideas", kind: .ideas).type, .keep)
        XCTAssertEqual(list("Groceries", kind: .shopping).type, .gone)
        XCTAssertEqual(list("Packing", kind: .packing).type, .gone)
        XCTAssertEqual(list("Stuff").type, .gone)

        // A section 50 list keeps what it was for; the switch wins once set.
        var fifty = list("Restaurants", kind: .places)
        fifty.purpose = .get
        XCTAssertEqual(fifty.type, .gone)
        fifty.style = .keep
        XCTAssertTrue(fifty.keepsDone)
    }

    func testNewListsAreWhatTheChipsSay() throws {
        let store = ItemStore(database: try AppDatabase.empty())
        let plain = store.createList(name: "TWS3")
        XCTAssertEqual(plain.type, .gone)
        XCTAssertEqual(plain.addOns, nil)
        XCTAssertNil(plain.stores)
        let books = store.createList(name: "Books", addOns: ListAddOns(ratings: [RatingScale(name: "Rating", style: .stars)]),
                                     keepsDone: true)
        XCTAssertTrue(books.keepsDone)
        XCTAssertNil(books.stores)
        let groceries = store.createList(name: "Groceries", kind: .shopping)
        XCTAssertEqual(groceries.stores, [])
        XCTAssertTrue(groceries.popsUpAtStores(mine: true))

        store.addEntry("Dune", to: books)
        store.setFields(ListAddOns(), keepsDone: false, popsUp: true, of: books)
        let after = try XCTUnwrap(store.lists.first { $0.id == books.id })
        XCTAssertEqual(after.type, .gone)
        XCTAssertEqual(after.stores, [])
        XCTAssertEqual(store.entries(in: after).map(\.text), ["Dune"])
    }

    func testPinningStaysOnThisPhoneWhenShared() throws {
        let store = ItemStore(database: try AppDatabase.empty())
        let groceries = store.createList(name: "Groceries", kind: .shopping)
        store.setPinned(groceries, true, now: now)
        var mine = try XCTUnwrap(store.lists.first { $0.id == groceries.id })
        XCTAssertEqual(mine.pinnedAt, now)

        // A friend renames it: my pin stays, and so does the type.
        var theirs = SharedList(mine)
        theirs.name = "Groceries 🛒"
        theirs.style = nil  // an older app that doesn't know types
        theirs.apply(to: &mine)
        XCTAssertEqual(mine.name, "Groceries 🛒")
        XCTAssertEqual(mine.pinnedAt, now)
        XCTAssertEqual(mine.style, .gone)

        store.setPinned(mine, false)
        XCTAssertNil(store.lists.first { $0.id == groceries.id }?.pinnedAt)
    }

    // MARK: Sections (48.1)

    func testPinnedThenSharedAndMineInTheOrderIPick() {
        let groceries = list("Groceries", daysAgo: 9, pinnedDaysAgo: 1)
        let packing = list("Packing", daysAgo: 8, pinnedDaysAgo: 2)
        let restaurants = list("Restaurants", daysAgo: 5)
        let movies = list("Movies", daysAgo: 1)
        var gone = list("Old", daysAgo: 1)
        gone.deletedAt = now
        let lists = [groceries, packing, restaurants, movies, gone]
        let shared: Set<String> = [restaurants.id, groceries.id]

        let home = ListsHome.build(lists, isShared: { shared.contains($0) }, sort: .newest, first: .shared,
                                   use: [:], order: [], now: now)
        XCTAssertEqual(home.sections.map(\.kind), [.pinned, .shared, .mine])
        // Pinned in the order I pinned them, even a shared one.
        XCTAssertEqual(home.sections[0].lists.map(\.name), ["Packing", "Groceries"])
        XCTAssertEqual(home.sections[1].lists.map(\.name), ["Restaurants"])
        XCTAssertEqual(home.sections[2].lists.map(\.name), ["Movies"])

        let mineFirst = ListsHome.build(lists, isShared: { shared.contains($0) }, sort: .newest, first: .mine,
                                        use: [:], order: [], now: now)
        XCTAssertEqual(mineFirst.sections.map(\.kind), [.pinned, .mine, .shared])
    }

    func testFiveThenMoreButPinnedShowsAll() {
        let lists = (0..<8).map { list("List \($0)", daysAgo: Double($0)) }
        let cut = ListsHome.visible(lists, kind: .mine, expanded: false)
        XCTAssertEqual(cut.shown.count, 5)
        XCTAssertEqual(cut.hidden, 3)
        XCTAssertEqual(ListsHome.visible(lists, kind: .mine, expanded: true).hidden, 0)
        XCTAssertEqual(ListsHome.visible(lists, kind: .pinned, expanded: false).shown.count, 8)
        XCTAssertEqual(ListsHome.visible(Array(lists.prefix(5)), kind: .shared, expanded: false).hidden, 0)
    }

    // MARK: Sort (48.15)

    func testMostUsedCountsRecentUseThenLastUse() {
        let a = list("A", daysAgo: 3), b = list("B", daysAgo: 2), c = list("C", daysAgo: 1)
        let day = 86_400.0
        let use: [String: [Date]] = [
            a.id: [now.addingTimeInterval(-90 * day), now.addingTimeInterval(-89 * day), now.addingTimeInterval(-88 * day)],  // old
            b.id: [now.addingTimeInterval(-2 * day), now.addingTimeInterval(-day)],
            c.id: [now.addingTimeInterval(-3 * day), now.addingTimeInterval(-60)],
        ]
        let sorted = ListsHome.sorted([a, b, c], by: .mostUsed, use: use, order: [], now: now)
        XCTAssertEqual(sorted.map(\.name), ["C", "B", "A"])

        let recent = ListsHome.sorted([a, b, c], by: .recent, use: use, order: [], now: now)
        XCTAssertEqual(recent.map(\.name), ["C", "B", "A"])
    }

    func testNewestAToZAndMyOrder() {
        let zebra = list("zebra", daysAgo: 3), apple = list("Apple", daysAgo: 1), mango = list("Mango", daysAgo: 2)
        let lists = [zebra, apple, mango]
        XCTAssertEqual(ListsHome.sorted(lists, by: .newest, use: [:], order: [], now: now).map(\.name),
                       ["Apple", "Mango", "zebra"])
        XCTAssertEqual(ListsHome.sorted(lists, by: .az, use: [:], order: [], now: now).map(\.name),
                       ["Apple", "Mango", "zebra"])
        // A list I haven't placed yet shows up top, where I'll see it.
        XCTAssertEqual(ListsHome.sorted(lists, by: .mine, use: [:], order: [zebra.id, mango.id], now: now).map(\.name),
                       ["Apple", "zebra", "Mango"])
    }

    func testUseIsKeptOnThePhoneAndCapped() throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "ListsHomeTests"))
        defaults.removePersistentDomain(forName: "ListsHomeTests")
        for i in 0..<40 { ListUse.record("l1", now: now.addingTimeInterval(Double(i)), defaults) }
        ListUse.record("l2", now: now, defaults)
        XCTAssertEqual(ListUse.all(defaults)["l1"]?.count, ListUse.keep)
        XCTAssertEqual(ListUse.all(defaults)["l1"]?.last, now.addingTimeInterval(39))
        ListUse.forget("l1", defaults)
        XCTAssertNil(ListUse.all(defaults)["l1"])
        XCTAssertEqual(ListUse.all(defaults)["l2"], [now])
    }

    // MARK: Words

    func testSubtitlesFollowTheType() {
        let movies = list("Movies", kind: .ideas)
        let groceries = list("Groceries", kind: .shopping)
        XCTAssertEqual(ListsHome.subtitle(movies, open: 4, done: 9), "9 done · 4 want to")
        XCTAssertEqual(ListsHome.subtitle(movies, open: 4, done: 0), "4 want to")
        XCTAssertEqual(ListsHome.subtitle(movies, open: 0, done: 1), "1 done")
        XCTAssertEqual(ListsHome.subtitle(groceries, open: 3, done: 2), "3 left")
        XCTAssertEqual(ListsHome.subtitle(groceries, open: 0, done: 2), "All done ✓")
        XCTAssertEqual(ListsHome.subtitle(groceries, open: 0, done: 0), "Empty")
    }

    func testMadeAndUpdatedStamp() {
        let made = calendar.date(from: DateComponents(year: 2027, month: 1, day: 3, hour: 12))!
        let today = calendar.date(from: DateComponents(year: 2027, month: 1, day: 10, hour: 18))!
        let yesterday = calendar.date(byAdding: .day, value: -1, to: today)!
        XCTAssertEqual(ListsHome.stamp(made: made, updated: today, now: today, calendar: calendar),
                       "Made Jan 3 · updated today")
        XCTAssertEqual(ListsHome.stamp(made: made, updated: yesterday, now: today, calendar: calendar),
                       "Made Jan 3 · updated yesterday")
        let lastYear = calendar.date(from: DateComponents(year: 2026, month: 3, day: 3, hour: 12))!
        XCTAssertEqual(ListsHome.stamp(made: lastYear, updated: made, now: today, calendar: calendar),
                       "Made Mar 3, 2026 · updated Jan 3")
    }

    // MARK: Search (48.13)

    func testSearchFindsThingsOnEveryListAndListNames() {
        let recipes = list("Recipes", kind: .ideas)
        let restaurants = list("Restaurants", kind: .places)
        let tacoNight = list("Taco night")
        var birria = ListEntry(listId: recipes.id, text: "Birria Tacos")
        birria.isDone = true
        let haven = ListEntry(listId: restaurants.id, text: "Taco Haven")
        let gordo = ListEntry(listId: restaurants.id, text: "El Gordo", note: "best tacos")
        var gone = ListEntry(listId: restaurants.id, text: "Taco Bell")
        gone.deletedAt = now
        let groups = ListSearch.groups("taco", lists: [recipes, restaurants, tacoNight],
                                       entries: [birria, haven, gordo, gone])
        XCTAssertEqual(groups.map(\.list.name), ["Restaurants", "Recipes", "Taco night"])
        XCTAssertEqual(Set(groups[0].entries.map(\.text)), ["Taco Haven", "El Gordo"])
        XCTAssertTrue(groups[2].entries.isEmpty)
        XCTAssertTrue(ListSearch.groups("  ", lists: [recipes], entries: [birria]).isEmpty)
    }

    func testSearchFindsToDosButNotWorkSessions() {
        let todo = Item(title: "Buy taco shells")
        var session = Item(title: "Taco paper · work on it")
        session.sessionFor = "paper"
        let plan = Item(title: "Taco Tuesday", kind: .plan)
        XCTAssertEqual(ListSearch.todos("taco", items: [todo, session, plan]).map(\.title), ["Buy taco shells"])
    }
}
