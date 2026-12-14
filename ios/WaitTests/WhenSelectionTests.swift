import XCTest
@testable import Wait

final class WhenSelectionTests: XCTestCase {
    private let calendar = TestClock.calendar

    func testWeekendFromMidweekSaturdayAndSunday() {
        let fromWednesday = WhenSelection.weekend(from: TestClock.now, calendar: calendar)
        XCTAssertEqual(fromWednesday.0, TestClock.day(12))
        XCTAssertEqual(fromWednesday.1, TestClock.day(13))

        let fromSaturday = WhenSelection.weekend(from: TestClock.date(2026, 12, 12, 10), calendar: calendar)
        XCTAssertEqual(fromSaturday.0, TestClock.day(12))
        XCTAssertEqual(fromSaturday.1, TestClock.day(13))

        let fromSunday = WhenSelection.weekend(from: TestClock.date(2026, 12, 13, 10), calendar: calendar)
        XCTAssertEqual(fromSunday.0, TestClock.day(13))
        XCTAssertEqual(fromSunday.1, TestClock.day(13))
    }

    func testTonightIsThisEvening() {
        var item = Item(title: "Drinks")
        WhenSelection(kind: .tonight).apply(to: &item, now: TestClock.now, calendar: calendar)

        XCTAssertEqual(item.timePrecision, .partOfDay)
        XCTAssertEqual(item.partOfDay, .evening)
        XCTAssertEqual(item.startAt, TestClock.day(9))
    }

    func testWeekendBecomesARange() {
        var item = Item(title: "Hang out")
        WhenSelection(kind: .weekend).apply(to: &item, now: TestClock.now, calendar: calendar)

        XCTAssertEqual(item.timePrecision, .range)
        XCTAssertEqual(item.startAt, TestClock.day(12))
        XCTAssertEqual(item.endAt, TestClock.day(13))
    }

    func testNoDateClearsTime() {
        var item = Item.on(10)
        WhenSelection(kind: .none).apply(to: &item, now: TestClock.now, calendar: calendar)

        XCTAssertEqual(item.timePrecision, .none)
        XCTAssertNil(item.startAt)
    }

    func testEditingRoundTripKeepsExactTimeAndRanges() {
        var lunch = Item(title: "Lunch")
        lunch.timePrecision = .exact
        lunch.startAt = TestClock.date(2026, 12, 11, 12, 30)

        var copy = lunch
        WhenSelection.from(lunch).apply(to: &copy, now: TestClock.now, calendar: calendar)
        XCTAssertEqual(copy.timePrecision, .exact)
        XCTAssertEqual(copy.startAt, lunch.startAt)

        var trip = Item.on(20, "Trip", precision: .range)
        trip.endAt = TestClock.day(27)
        var tripCopy = trip
        WhenSelection.from(trip).apply(to: &tripCopy, now: TestClock.now, calendar: calendar)
        XCTAssertEqual(tripCopy.timePrecision, .range)
        XCTAssertEqual(tripCopy.endAt, TestClock.day(27))
    }

    func testMovedToTomorrowKeepsTheKindOfTime() {
        var appointment = Item(title: "Doctor")
        appointment.timePrecision = .exact
        appointment.startAt = TestClock.date(2026, 12, 9, 11)
        let movedAppointment = appointment.movedToTomorrow(now: TestClock.now, calendar: calendar)
        XCTAssertEqual(movedAppointment.startAt, TestClock.date(2026, 12, 10, 11))

        let undated = Item(title: "Call landlord")
        let movedUndated = undated.movedToTomorrow(now: TestClock.now, calendar: calendar)
        XCTAssertEqual(movedUndated.timePrecision, .day)
        XCTAssertEqual(movedUndated.startAt, TestClock.day(10))

        var weekend = Item.on(5, "Weekend", precision: .range)
        weekend.endAt = TestClock.day(6)
        let movedWeekend = weekend.movedToTomorrow(now: TestClock.now, calendar: calendar)
        XCTAssertEqual(movedWeekend.startAt, TestClock.day(10))
        XCTAssertEqual(movedWeekend.endAt, TestClock.day(11))
    }
}

final class EventLengthTests: XCTestCase {
    private let calendar = TestClock.calendar

    func testSetTimeWithLengthSavesAnEndAndReadsBack() {
        var selection = WhenSelection(kind: .custom, date: TestClock.date(2026, 12, 11, 19), mode: .exact)
        selection.duration = 90
        var item = Item(title: "Book club")
        selection.apply(to: &item, now: TestClock.now, calendar: calendar)
        XCTAssertEqual(item.endAt, TestClock.date(2026, 12, 11, 20, 30))
        XCTAssertEqual(WhenSelection.from(item).duration, 90)
    }

    func testNoLengthMeansNoEnd() {
        var item = Item(title: "Call")
        WhenSelection(kind: .custom, date: TestClock.date(2026, 12, 11, 19), mode: .exact)
            .apply(to: &item, now: TestClock.now, calendar: calendar)
        XCTAssertNil(item.endAt)
        XCTAssertNil(WhenSelection.from(item).duration)
    }

    func testLengthOnlyCountsForASetTime() {
        var selection = WhenSelection(kind: .custom, date: TestClock.date(2026, 12, 11, 19), mode: .allDay)
        selection.duration = 60
        var item = Item(title: "Errands")
        selection.apply(to: &item, now: TestClock.now, calendar: calendar)
        XCTAssertNil(item.endAt)
    }

    func testLengthLabels() {
        XCTAssertEqual(WhenSelection.lengthLabel(30), "30 min")
        XCTAssertEqual(WhenSelection.lengthLabel(60), "1 hr")
        XCTAssertEqual(WhenSelection.lengthLabel(90), "1 hr 30 min")
        XCTAssertEqual(WhenSelection.lengthLabel(120), "2 hrs")
    }
}

final class RepeatEndTests: XCTestCase {
    private let calendar = TestClock.calendar

    func testNeverHasNoLastDay() {
        let rule = RepeatRule(unit: .week)
        XCTAssertNil(RepeatEnd.until(.never, rule: rule, start: TestClock.date(2026, 12, 9, 19),
                                     date: TestClock.now, times: 10, calendar: calendar))
    }

    func testAfterThreeMonths() {
        let rule = RepeatRule(unit: .week)
        let until = RepeatEnd.until(.afterMonths(3), rule: rule, start: TestClock.date(2026, 12, 9, 19),
                                    date: TestClock.now, times: 10, calendar: calendar)
        XCTAssertEqual(until, TestClock.date(2027, 3, 9))
    }

    func testAfterTimesCountsTheFirstOne() {
        // Wednesdays from Dec 9: the 4th is Dec 30.
        let rule = RepeatRule(unit: .week)
        let until = RepeatEnd.until(.afterTimes, rule: rule, start: TestClock.date(2026, 12, 9, 19),
                                    date: TestClock.now, times: 4, calendar: calendar)
        XCTAssertEqual(until, TestClock.date(2026, 12, 30))
    }

    func testOnADayNeverBeforeTheStart() {
        let rule = RepeatRule(unit: .day)
        let until = RepeatEnd.until(.onDate, rule: rule, start: TestClock.date(2026, 12, 9, 19),
                                    date: TestClock.date(2026, 12, 1), times: 10, calendar: calendar)
        XCTAssertEqual(until, TestClock.date(2026, 12, 9))
    }

    func testAnEndedRepeatStillReadsAsItsPreset() {
        let rule = RepeatRule(unit: .day, until: TestClock.date(2027, 1, 1))
        XCTAssertEqual(RepeatOption.from(rule, start: TestClock.now), .daily)
    }
}

final class CustomRepeatTests: XCTestCase {
    private let calendar = TestClock.calendar

    func testEveryTwoWeeksOnMondayAndWednesday() {
        let rule = RepeatOption.customRule(every: 2, unit: .week, weekdays: [4, 2], monthDay: nil,
                                           start: TestClock.now, calendar: calendar)
        XCTAssertEqual(rule, RepeatRule(every: 2, unit: .week, weekdays: [2, 4]))
        XCTAssertEqual(RepeatOption.from(rule, start: TestClock.now), .everyTwoWeeks)
    }

    func testEveryThreeDaysIsCustom() {
        let rule = RepeatOption.customRule(every: 3, unit: .day, weekdays: [2], monthDay: nil,
                                           start: TestClock.now, calendar: calendar)
        XCTAssertEqual(rule, RepeatRule(every: 3, unit: .day))
        XCTAssertEqual(RepeatOption.from(rule, start: TestClock.now), .custom)
    }

    func testMonthsKeepTheDay() {
        let rule = RepeatOption.customRule(every: 2, unit: .month, weekdays: [], monthDay: nil,
                                           start: TestClock.now, calendar: calendar)
        XCTAssertEqual(rule.monthDay, 9)
        XCTAssertEqual(rule.every, 2)
    }

    func testEveryIsKeptSensible() {
        XCTAssertEqual(RepeatOption.customRule(every: 0, unit: .year, weekdays: [], monthDay: nil,
                                               start: nil, calendar: calendar).every, 1)
    }

    func testUnitNames() {
        XCTAssertEqual(RepeatOption.unitName(.week, count: 1), "week")
        XCTAssertEqual(RepeatOption.unitName(.day, count: 3), "days")
    }
}

final class WhenRowsTests: XCTestCase {
    private let calendar = TestClock.calendar

    func testQuickPicksDontOfferNoDate() {
        XCTAssertFalse(WhenSelection.quickPicks.contains(.none))
    }

    func testTonightShowsAsEveningAndPinsToToday() {
        let tonight = WhenSelection(kind: .tonight)
        XCTAssertEqual(tonight.shownMode, .part(.evening))
        let pinned = tonight.pinned(now: TestClock.now, calendar: calendar)
        XCTAssertEqual(pinned.kind, .custom)
        XCTAssertEqual(pinned.mode, .part(.evening))
        XCTAssertEqual(calendar.startOfDay(for: pinned.date), TestClock.date(2026, 12, 9))
    }

    func testTomorrowPinsToTomorrowAnyTime() {
        let pinned = WhenSelection(kind: .tomorrow).pinned(now: TestClock.now, calendar: calendar)
        XCTAssertEqual(pinned.date, TestClock.date(2026, 12, 10))
        XCTAssertEqual(pinned.mode, .allDay)
    }

    func testPickedDayAndWeekendStayAsTheyAre() {
        let picked = WhenSelection(kind: .custom, date: TestClock.date(2026, 12, 15, 17, 30), mode: .exact)
        XCTAssertEqual(picked.pinned(now: TestClock.now, calendar: calendar), picked)
        let weekend = WhenSelection(kind: .weekend)
        XCTAssertEqual(weekend.pinned(now: TestClock.now, calendar: calendar), weekend)
    }

    func testFirstTimeIsNextHourTodayElseNine() {
        XCTAssertEqual(WhenSelection.firstTime(on: TestClock.date(2026, 12, 9), now: TestClock.now, calendar: calendar),
                       TestClock.date(2026, 12, 9, 11))
        XCTAssertEqual(WhenSelection.firstTime(on: TestClock.date(2026, 12, 15), now: TestClock.now, calendar: calendar),
                       TestClock.date(2026, 12, 15, 9))
    }
}
