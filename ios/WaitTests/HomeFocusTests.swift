import XCTest
import SwiftUI
@testable import Wait

/// What Home puts first. Now = Wed Dec 9 2026, 10:00.
final class HomeFocusTests: XCTestCase {
    private let calendar = TestClock.calendar
    private let now = TestClock.now

    private func todo(_ title: String, must: Bool = false, due: Date? = nil) -> Item {
        var item = Item(title: title)
        item.importance = must ? .must : .nice
        item.dueAt = due
        return item
    }

    func testImportantThings() {
        XCTAssertTrue(HomeFocus.isImportant(todo("Call landlord", must: true), now: now, calendar: calendar))
        XCTAssertTrue(HomeFocus.isImportant(todo("Discussion post", due: TestClock.date(2026, 12, 9, 23, 59)),
                                            now: now, calendar: calendar))
        XCTAssertFalse(HomeFocus.isImportant(todo("Water the plants"), now: now, calendar: calendar))
        XCTAssertFalse(HomeFocus.isImportant(todo("Essay", due: TestClock.date(2026, 12, 20)), now: now, calendar: calendar))
        var late = todo("Laundry")
        late.startAt = TestClock.date(2026, 12, 7, 18)
        late.timePrecision = .exact
        XCTAssertTrue(HomeFocus.isImportant(late, now: now, calendar: calendar))
    }

    func testDoThisNowSkipsTheSmallStuff() {
        let hours = Slotting.Window(start: 8 * 60, end: 22 * 60)
        let items = [todo("Water the plants"), todo("Laundry"), todo("Call landlord", must: true)]
        XCTAssertEqual(HomeFocus.doThisNow(items, now: now, hours: hours, calendar: calendar)?.item.title, "Call landlord")
        XCTAssertNil(HomeFocus.doThisNow(items, skipping: [items[2].id], now: now, hours: hours, calendar: calendar))
        XCTAssertNil(HomeFocus.doThisNow([todo("Water the plants")], now: now, hours: hours, calendar: calendar))
    }

    func testThenIsWhatsDueLaterToday() {
        let post = todo("Discussion post", due: TestClock.date(2026, 12, 9, 23, 59))
        let quiz = todo("Quiz", due: TestClock.date(2026, 12, 13, 23, 59))
        XCTAssertEqual(HomeFocus.thenDue([quiz, post], after: nil, now: now, calendar: calendar)?.title, "Discussion post")
        XCTAssertNil(HomeFocus.thenDue([quiz], after: nil, now: now, calendar: calendar))
    }

    func testComingUpIsOneListSoonestFirst() {
        let quiz = todo("Quiz", due: TestClock.date(2026, 12, 13, 23, 59))
        var dentist = Item(title: "Dentist")
        dentist.kind = .plan
        dentist.startAt = TestClock.date(2026, 12, 10, 7)
        XCTAssertEqual(HomeFocus.comingUp(due: [quiz], plans: [dentist, quiz]).map(\.title), ["Dentist", "Quiz"])
    }

    func testChatKnowsWhenToPick() {
        XCTAssertTrue(FocusAsk.matches("what should I do now?"))
        XCTAssertTrue(FocusAsk.matches("I'm so overwhelmed"))
        XCTAssertTrue(FocusAsk.matches("no sé qué hacer"))
        XCTAssertFalse(FocusAsk.matches("dinner with Maya friday"))
    }

    func testHelpMeChoose() {
        XCTAssertTrue(FocusAsk.matchesChoose("Help me choose"))
        XCTAssertTrue(FocusAsk.matchesChoose("which first, laundry or email?"))
        XCTAssertTrue(FocusAsk.matchesChoose("ayúdame a elegir"))
        XCTAssertFalse(FocusAsk.matchesChoose("choose a gift for mom friday"))
        let picks = ["Laundry", "Email", "Taxes"].map { PickThree.Pick(item: Item(title: $0), minutes: 20, reason: "") }
        XCTAssertEqual(FocusAsk.ordered(picks, chosen: picks[1].id).map(\.item.title), ["Email", "Laundry", "Taxes"])
        XCTAssertEqual(FocusAsk.ordered(picks, chosen: nil).map(\.item.title), ["Laundry", "Email", "Taxes"])
        XCTAssertEqual(FocusAsk.ordered(picks, chosen: "gone").map(\.item.title), ["Laundry", "Email", "Taxes"])
    }
}

final class CalendarModeTests: XCTestCase {
    func testFirstViewFollowsHowIPlan() {
        XCTAssertEqual(CalendarView.defaultMode(.byTheHour), .threeDay)
        XCTAssertEqual(CalendarView.defaultMode(.inBetween), .week)
        XCTAssertEqual(CalendarView.defaultMode(.messy), .month)
        XCTAssertEqual(CalendarView.Mode.allCases.map(\.label), ["Month", "Week", "3 Day"])
    }
}

final class ChatSheetTests: XCTestCase {
    func testTalkingOpensHalfwayTypingOpensFull() {
        XCTAssertEqual(RootView.firstDetent(.voice), .medium)
        XCTAssertEqual(RootView.firstDetent(.typing), .large)
        XCTAssertEqual(RootView.firstDetent(.prefilled("hi")), .large)
    }
}
