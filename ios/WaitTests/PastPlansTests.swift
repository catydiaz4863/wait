import XCTest
@testable import Wait

/// The chat and my past: the phone searches it and sends only the matches.
final class PastPlansTests: XCTestCase {
    private let calendar = TestClock.calendar
    private let now = TestClock.now  // Wed Dec 9 2026, 10:00

    private func plan(_ title: String, _ start: Date, hours: Double = 1, status: Item.Status = .done,
                      location: String? = nil, people: [String]? = nil, keepPrivate: Bool? = nil) -> Item {
        var item = Item(title: title)
        item.kind = .plan
        item.status = status
        item.timePrecision = .exact
        item.startAt = start
        item.endAt = start.addingTimeInterval(hours * 3600)
        item.location = location
        item.people = people
        item.keepPrivate = keepPrivate
        return item
    }

    private lazy var vet = plan("Vet appointment", TestClock.date(2026, 12, 9, 9), location: "Brookside Animal Clinic", people: ["Sam"])
    private lazy var dinner = plan("Dinner", TestClock.date(2026, 11, 14, 19, 30), location: "Casa Mono", people: ["Sam"])
    private lazy var pottery = plan("Pottery class", TestClock.date(2026, 11, 22, 11), people: ["Sam", "Maya"])
    private lazy var gift = plan("Gift shopping", TestClock.date(2026, 11, 29, 14), people: ["Sam"], keepPrivate: true)
    private lazy var dentist = plan("Dentist", TestClock.date(2026, 11, 3, 15))
    private lazy var october = plan("Brunch", TestClock.date(2026, 10, 10, 11), people: ["Sam"])
    private lazy var coming = plan("Concert", TestClock.date(2026, 12, 12, 20), status: .open, people: ["Sam"])

    private var all: [Item] { [vet, dinner, pottery, gift, dentist, october, coming] }

    func testOnlyLooksBackWhenTheMessageDoes() {
        XCTAssertNil(PastPlans.look("dinner with sam friday at 7", items: all, open: [:], now: now, calendar: calendar))
        XCTAssertNotNil(PastPlans.look("where did sam and i go last month?", items: all, open: [:], now: now, calendar: calendar))
        XCTAssertNotNil(PastPlans.look("same as last time but friday", items: all, open: [:], now: now, calendar: calendar))
    }

    func testLastMonthWithSamSendsOnlyThoseAndKeepsPrivateOnesOut() throws {
        let look = try XCTUnwrap(PastPlans.look("Where did Sam and I go last month?", items: all, open: [:], now: now, calendar: calendar))
        // Most recent first; not the dentist (no Sam), not October, not what's coming.
        XCTAssertEqual(look.sentItems.map(\.title), ["Pottery class", "Dinner"])
        XCTAssertEqual(Set(look.sent.keys), ["p1", "p2"])
        XCTAssertEqual(look.keptOut.map(\.title), ["Gift shopping"])
        XCTAssertEqual(look.searched, 5)  // past and not private
    }

    func testLikeThisMorningsFindsTheVetVisit() throws {
        let look = try XCTUnwrap(PastPlans.look(
            "Make another vet appointment like this morning's, for Friday at 10", items: all, open: [:], now: now, calendar: calendar))
        XCTAssertEqual(look.sentItems.map(\.title), ["Vet appointment"])
    }

    func testNothingMatchingSendsNothing() throws {
        let look = try XCTUnwrap(PastPlans.look("where did I go with Priya last month?", items: all, open: [:], now: now, calendar: calendar))
        XCTAssertTrue(look.sent.isEmpty)
        XCTAssertEqual(PastPlans.footnote(look), "Searched your past plans on this phone. Nothing from them went to AI.")
    }

    func testWhatTheChatAlreadySeesIsntSentAgain() throws {
        let look = try XCTUnwrap(PastPlans.look("like this morning's", items: all, open: ["i1": vet], now: now, calendar: calendar))
        XCTAssertFalse(look.sentItems.contains { $0.id == vet.id })
    }

    func testMonthNamesAndSpanish() {
        let november = PastPlans.window(in: "what did we do in November?", now: now, calendar: calendar)
        XCTAssertEqual(november?.start, TestClock.date(2026, 11, 1))
        XCTAssertEqual(PastPlans.window(in: "¿dónde fuimos el mes pasado?", now: now, calendar: calendar)?.start, TestClock.date(2026, 11, 1))
        XCTAssertNil(PastPlans.window(in: "may I move the dentist", now: now, calendar: calendar))
        XCTAssertEqual(PastPlans.window(in: "yesterday's lunch", now: now, calendar: calendar)?.start, TestClock.date(2026, 12, 8))
    }

    func testPastItemsGoOutWithWhatHappened() {
        let wire = ExistingItem(ref: "p1", item: dinner, calendar: calendar, status: PastPlans.status(dinner))
        XCTAssertEqual(wire.status, "done")
        XCTAssertEqual(wire.location, "Casa Mono")
        XCTAssertEqual(PastPlans.status(plan("Lunch", TestClock.date(2026, 12, 1, 12), status: .open)), "passed")
    }

    func testACopyGetsTheExactSpotAndSaysWhatCameAlong() {
        var source = vet
        source.place = Place(name: "Brookside Animal Clinic", address: "1420 Brookside Ave", latitude: 40.7, longitude: -74.0)
        let look = PastLook(asked: "like this morning's", searched: 5, sent: ["p1": source], keptOut: [])
        var made = plan("Vet appointment", TestClock.date(2027, 1, 1, 10), status: .open, location: "Brookside Animal Clinic", people: ["Sam"])
        made.place = nil
        var result = CaptureResult(created: [made], changes: [], summary: "Booked it", question: nil)
        PastPlans.apply(look, answerRefs: ["p1"], to: &result)
        XCTAssertEqual(result.created[0].place, source.place)
        XCTAssertEqual(result.copiedFrom[made.id]?.id, source.id)
        XCTAssertTrue(result.answerItems.isEmpty)  // shown as "Copied from", not again
        XCTAssertEqual(PastPlans.copied(from: source, to: result.created[0]), ["Place", "Address", "Who", "How long"])
        XCTAssertEqual(PastPlans.when(source, now: now, calendar: calendar), "this morning")
    }

    func testAnAnswerAboutThePastShowsThosePlans() {
        let look = PastLook(asked: "where did we go", searched: 5, sent: ["p1": pottery, "p2": dinner], keptOut: [])
        var result = CaptureResult(created: [], changes: [], summary: nil, question: nil, answer: "2 places")
        PastPlans.apply(look, answerRefs: ["p1", "p2", "i9"], to: &result)
        XCTAssertEqual(result.answerItems.map(\.title), ["Pottery class", "Dinner"])
        XCTAssertEqual(PastPlans.tag(result.answerItems[0]), "Done")
    }
}
