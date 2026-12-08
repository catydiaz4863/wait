import XCTest
@testable import Wait

/// Classes that run long. Now is Wed Dec 9 2026, 10:00.
final class EffortTests: XCTestCase {
    private let calendar = TestClock.calendar
    private let now = TestClock.now

    private func deadline(_ title: String, dueDay: Int, doneDay: Int?) -> Item {
        var item = Item(title: title)
        item.dueAt = TestClock.date(2026, 11, dueDay, 23, 59)
        if let doneDay {
            item.status = .done
            item.completedAt = TestClock.date(2026, 11, doneDay, 20)
        }
        return item
    }

    func testCourseFromTheTitle() {
        XCTAssertEqual(Effort.course(of: Item(title: "Pharm: Ch. 12 quiz")), "Pharm")
        XCTAssertEqual(Effort.course(of: Item(title: "Work on: Med-Surg: Care plan")), "Med-Surg")
        XCTAssertNil(Effort.course(of: Item(title: "Gym")))
    }

    func testAClassThatKeepsRunningLateIsNoticedOnce() {
        let items = [
            deadline("Pharm: Quiz 1", dueDay: 1, doneDay: 2),    // late
            deadline("Pharm: Quiz 2", dueDay: 8, doneDay: 10),   // late
            deadline("Pharm: Quiz 3", dueDay: 15, doneDay: 14),  // on time
            deadline("Med-Surg: Care plan", dueDay: 8, doneDay: 5),
        ]
        let found = Effort.insights(items: items, moves: [:], memories: [], now: now, calendar: calendar)
        XCTAssertEqual(found.map(\.title), ["Pharm tends to run long"])
        guard case .learned(let memory, _, _) = found.first?.kind else { return XCTFail("not a learned insight") }
        XCTAssertTrue(Effort.isHard("Pharm", memories: [Memory(text: memory, category: .routine, source: .me)]))

        // Once it's known, no more card.
        let known = [Memory(text: "Pharmacology takes them longer than planned", category: .routine, source: .chat)]
        XCTAssertTrue(Effort.insights(items: items, moves: [:], memories: known, now: now, calendar: calendar).isEmpty)
    }

    func testPushedSessionsCountAsRough() {
        let quiz1 = deadline("Pharm: Quiz 1", dueDay: 1, doneDay: 1)
        let quiz2 = deadline("Pharm: Quiz 2", dueDay: 8, doneDay: 8)
        var session = Item(title: "Work on: Pharm: Quiz 2")
        session.sessionFor = quiz2.id
        let record = Effort.record(items: [quiz1, quiz2, session], moves: [session.id: 2], now: now, calendar: calendar)
        XCTAssertEqual(record["Pharm"]?.rough, 1)
        XCTAssertEqual(record["Pharm"]?.total, 2)
    }

    func testAHardClassGetsAHeadStartNudge() {
        var quiz = Item(title: "Pharm: Ch. 12 quiz")
        quiz.dueAt = TestClock.date(2026, 12, 13, 23, 59)
        let hard = [Memory(text: "Pharmacology is hard for them", category: .routine, source: .chat)]
        let notes = NotificationPlanner.plan(items: [quiz], now: now, calendar: calendar, memories: hard)
            .filter { $0.itemID == quiz.id }
        XCTAssertEqual(notes.first?.fireDate, TestClock.date(2026, 12, 11, 19))
        XCTAssertTrue(notes.first?.body.contains("head start") ?? false)
        XCTAssertEqual(NotificationPlanner.plan(items: [quiz], now: now, calendar: calendar)
            .filter { $0.itemID == quiz.id }.count, 2)
    }
}
