import XCTest
@testable import Wait

/// Seeing time with friends (section 40): levels, labels, the wire, "See with…" and
/// the chat's answers about friends. Now = Wed Dec 9 2026, 10:00.
final class SeeTimeTests: XCTestCase {
    private let calendar = TestClock.calendar
    private let now = TestClock.now

    private func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date { TestClock.date(2026, 12, day, hour, minute) }
    private func seconds(_ date: Date) -> Int { Int(date.timeIntervalSince1970) }

    private let angel = Friends.Friend(id: "a:angel", name: "Angel", freeLevel: .work)
    private let maya = Friends.Friend(id: "a:maya", name: "Maya", freeLevel: .busy)
    private let jordan = Friends.Friend(id: "a:jordan", name: "Jordan")
    private var crew: FriendCircle { FriendCircle(id: "c1", name: "The crew", members: ["a:angel", "a:maya", "a:jordan"]) }

    // MARK: Levels and labels

    func testEachLevelSeesOnlyItsShare() {
        let shift = FreeTime.Block(start: at(10, 9), end: at(10, 15), kind: .work)
        let dinner = FreeTime.Block(start: at(10, 18), end: at(10, 19), kind: .plan, title: "Dinner")
        XCTAssertTrue(shift.shown(to: .busy).isPlain)
        XCTAssertEqual(shift.shown(to: .work).kind, .work)
        XCTAssertTrue(dinner.shown(to: .work).isPlain)
        XCTAssertEqual(dinner.shown(to: .all).label, "Dinner")
        XCTAssertEqual(shift.label, "💼 Work")
        XCTAssertEqual(FreeTime.Block(start: at(10, 9), end: at(10, 10), kind: .school).label, "🎓 School")
        XCTAssertEqual(FreeTime.Block(start: at(10, 9), end: at(10, 10)).label, "Busy")
        XCTAssertTrue(FreeTime.Level.all > .work && FreeTime.Level.work > .busy && FreeTime.Level.busy > .none)
    }

    func testWireSendsNoMoreThanTheMostAnyoneSees() throws {
        let blocks = [
            FreeTime.Block(start: at(10, 9), end: at(10, 15), kind: .work),
            FreeTime.Block(start: at(10, 18), end: at(10, 19), kind: .plan, title: "Dinner"),
        ]
        let s1 = seconds(at(10, 9)), e1 = seconds(at(10, 15)), s2 = seconds(at(10, 18)), e2 = seconds(at(10, 19))
        func json(_ level: FreeTime.Level) throws -> String {
            String(decoding: try JSONEncoder().encode(FreeTime.wire(blocks, level: level)), as: UTF8.self)
        }
        XCTAssertEqual(try json(.busy), "[[\(s1),\(e1)],[\(s2),\(e2)]]")
        XCTAssertEqual(try json(.work), "[[\(s1),\(e1),1],[\(s2),\(e2)]]")
        XCTAssertEqual(try json(.all), "[[\(s1),\(e1),1],[\(s2),\(e2),3,\"Dinner\"]]")

        let back = FreeTime.blocks(try JSONDecoder().decode([FreeTime.Wire].self, from: Data(try json(.all).utf8)))
        XCTAssertEqual(back, blocks)
    }

    func testMyBusyNamesPlansAndLabelsShiftsButNotToDos() {
        var dinner = Item(title: "Dinner")
        dinner.kind = .plan
        dinner.timePrecision = .exact
        dinner.startAt = at(9, 18)
        dinner.endAt = at(9, 19)
        var todo = Item(title: "Secret dentist")
        todo.kind = .task
        todo.timePrecision = .exact
        todo.startAt = at(9, 12)
        todo.endAt = at(9, 13)
        let work = Schedule(name: "Work", week: [.init(weekday: 5, start: 9 * 60, end: 15 * 60)])
        let busy = FreeTimeShare.busy(items: [dinner, todo], schedules: [work], phone: [], now: now, calendar: calendar)
        XCTAssertTrue(busy.contains(FreeTime.Block(start: at(9, 12), end: at(9, 13))))
        XCTAssertTrue(busy.contains(FreeTime.Block(start: at(9, 18), end: at(9, 19), kind: .plan, title: "Dinner")))
        XCTAssertTrue(busy.contains(FreeTime.Block(start: at(10, 9), end: at(10, 15), kind: .work)))
        XCTAssertFalse(busy.contains { $0.title == "Secret dentist" })
    }

    // MARK: See with…

    func testPeopleFromFriendsAndCirclesOnceEachLeavingOutWhoDoesntShare() {
        let picks = SeeWith(friendIds: ["a:maya"], circleIds: ["c1"])
        let people = picks.people(friends: [angel, maya, jordan], circles: [crew])
        XCTAssertEqual(people.shown.map(\.id), ["a:maya", "a:angel"])
        XCTAssertEqual(people.left.map(\.id), ["a:jordan"])
        XCTAssertTrue(picks.usesCircle)
        XCTAssertEqual(SeeWith.leftOutNote(["Jordan"]), "Jordan isn’t sharing with you, so they’re left out.")
        XCTAssertEqual(SeeWith.leftOutNote(["Jordan", "Sam", "Leo"]), "Jordan, Sam and Leo aren’t sharing with you, so they’re left out.")
        XCTAssertNil(SeeWith.leftOutNote([]))
        XCTAssertEqual(SeeWith.freeLabel(friends: 1), "✨ Both free")
        XCTAssertEqual(SeeWith.freeLabel(friends: 2), "✨ All free")
        XCTAssertEqual(SeeWith.freeLabel(friends: 3), "✨ Everyone free")

        var toggled = SeeWith()
        toggled.toggle(friend: "a:maya")
        toggled.toggle(circle: "c1")
        toggled.toggle(friend: "a:maya")
        XCTAssertEqual(toggled, SeeWith(friendIds: [], circleIds: ["c1"]))
    }

    func testTheDayIsClippedAndOnlyTheComingWeekCanBeSeen() {
        let late = FreeTime.Block(start: at(10, 21), end: at(11, 2))
        XCTAssertEqual(SeeWith.onDay([late], day: at(10, 0), calendar: calendar),
                       [FreeTime.Block(start: at(10, 21), end: at(10, 22))])
        XCTAssertEqual(SeeWith.days(from: now, calendar: calendar).count, 7)
        let bands = SeeWith.freeBands(busy: [FreeTime.Block(start: at(10, 8), end: at(10, 15))],
                                      day: at(10, 0), now: now, calendar: calendar)
        XCTAssertEqual(bands, [FreeTime.Block(start: at(10, 15), end: at(10, 22))])
    }

    func testTheTimelineShowsTheWholeDayAndTwoDaysStopAtTheWeek() {
        let night = FreeTime.Block(start: at(10, 21), end: at(11, 2), kind: .work)
        XCTAssertEqual(SeeWith.inDay([night], day: at(10, 0), calendar: calendar),
                       [FreeTime.Block(start: at(10, 21), end: at(11, 0), kind: .work)])
        XCTAssertEqual(SeeWith.inDay([night], day: at(11, 0), calendar: calendar),
                       [FreeTime.Block(start: at(11, 0), end: at(11, 2), kind: .work)])
        XCTAssertEqual(SeeWith.clampedFirst(6, showing: 1), 6)
        XCTAssertEqual(SeeWith.clampedFirst(6, showing: 2), 5)
        XCTAssertEqual(SeeWith.clampedFirst(-1, showing: 2), 0)
    }

    func testFriendsShownTogetherNeverShareAColor() {
        let ids = (0..<8).map { "friend-\($0)" }
        let colors = FriendFace.colors(for: ids)
        XCTAssertEqual(Set(ids.compactMap { colors[$0] }).count, 8)
    }

    // MARK: Chat (40.5)

    func testNamesBecomeFriendsOrACircle() {
        let who = FriendTimes.resolve(["the crew", "Bob"], friends: [angel, maya, jordan], circles: [crew])
        XCTAssertEqual(who.shown.map(\.id), ["a:angel", "a:maya"])
        XCTAssertEqual(who.notSharing.map(\.id), ["a:jordan"])
        XCTAssertEqual(who.unknown, ["Bob"])
        XCTAssertTrue(who.circle)
        let one = FriendTimes.resolve(["angel"], friends: [angel, maya], circles: [crew])
        XCTAssertEqual(one.shown.map(\.id), ["a:angel"])
        XCTAssertFalse(one.circle)
        XCTAssertEqual(FriendTimes.notSharingNote(["Jordan"]), "Jordan doesn’t share their time, so I couldn’t check them.")
    }

    func testWhenAFriendWorks() {
        let blocks = [
            FreeTime.Block(start: at(10, 8), end: at(10, 14, 30), kind: .work),
            FreeTime.Block(start: at(11, 19), end: at(11, 22)),
        ]
        let days = FriendTimes.days(from: at(10, 0), to: at(11, 0), now: now, calendar: calendar)
        let week = FriendTimes.work(blocks, days: days, calendar: calendar)
        XCTAssertEqual(week.lines, [.init(day: at(10, 0), text: "8 AM – 2:30 PM")])
        XCTAssertEqual(week.off, [at(11, 0)])
        XCTAssertEqual(FriendTimes.span(at(11, 19), at(11, 22), calendar: calendar), "7 – 10 PM")
        XCTAssertEqual(FriendTimes.dayName(at(10, 0), now: now, calendar: calendar), "Tomorrow")
    }

    func testTimesTogetherOnePerDayFirst() {
        let busy = [FreeTime.Block(start: at(11, 8), end: at(11, 19)), FreeTime.Block(start: at(12, 8), end: at(12, 19))]
        let days = FriendTimes.days(from: at(11, 0), to: at(12, 0), now: now, calendar: calendar)
        let times = FriendTimes.together(busy: busy, days: days, part: "", minutes: 60, now: now, calendar: calendar)
        XCTAssertEqual(times, [FreeTime.Block(start: at(11, 19), end: at(11, 22)), FreeTime.Block(start: at(12, 19), end: at(12, 22))])
        let morning = FriendTimes.together(busy: [], days: [at(13, 0)], part: "morning", minutes: 60, now: now, calendar: calendar)
        XCTAssertEqual(morning.count, 1)
        XCTAssertTrue(calendar.component(.hour, from: morning[0].end) <= 12)
    }

    func testChatAboutFriendsAddsNothingAndKeepsTheirTimesOnThePhone() {
        let wire = FindTimeWire(title: "", minutes: 60, from: "2026-12-11", to: "2026-12-13", part: "",
                                with: ["the crew"], look: "")
        let free = CaptureMapper.freeTimes(wire, among: [], hours: Slotting.Window(start: 9 * 60, end: 21 * 60),
                                           now: now, calendar: calendar)
        XCTAssertEqual(free?.with, ["the crew"])
        XCTAssertEqual(free?.options, [])
        XCTAssertEqual(free?.from, at(11, 0))
    }
}
