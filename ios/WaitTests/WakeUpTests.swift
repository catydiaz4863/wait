import XCTest
@testable import Wait

final class WakeUpTests: XCTestCase {
    private let calendar = TestClock.calendar

    private func at(_ day: Int, _ hour: Int, _ minute: Int = 0, _ second: Int = 0) -> Date {
        TestClock.date(2026, 12, day, hour, minute).addingTimeInterval(Double(second))
    }

    private func plan(_ title: String = "Doctor", day: Int = 10, hour: Int = 8, minute: Int = 30,
                      must: Bool = true) -> Item {
        var item = Item(title: title)
        item.kind = .plan
        item.importance = must ? .must : .nice
        item.timePrecision = .exact
        item.startAt = at(day, hour, minute)
        return item
    }

    private func wake(wakeAt: Date? = nil, eventAt: Date? = nil, minutes: Int = 20) -> WakeUp {
        var wake = WakeUp(itemId: "doc", title: "Doctor", eventAt: eventAt ?? at(10, 8, 30),
                          wakeAt: wakeAt ?? at(10, 7, 30), minutes: minutes)
        WakeUps.opening(&wake, calendar: calendar)
        return wake
    }

    // MARK: - Which plans

    func testOnlyImportantMorningPlansAreOffered() {
        XCTAssertTrue(WakeUps.isCandidate(plan(), calendar: calendar))
        XCTAssertFalse(WakeUps.isCandidate(plan(must: false), calendar: calendar), "a nice-to-have")
        XCTAssertFalse(WakeUps.isCandidate(plan(hour: 14), calendar: calendar), "the afternoon")
        var locked = plan(must: false)
        locked.firmness = .locked
        XCTAssertTrue(WakeUps.isCandidate(locked, calendar: calendar), "can't-miss counts too")
        var todo = plan()
        todo.kind = .task
        XCTAssertFalse(WakeUps.isCandidate(todo, calendar: calendar))
    }

    func testWakesAnHourBeforeOnAFiveMinuteMark() {
        XCTAssertEqual(WakeUps.defaultWakeAt(for: at(10, 8, 30), calendar: calendar), at(10, 7, 30))
        XCTAssertEqual(WakeUps.defaultWakeAt(for: at(10, 8, 12), calendar: calendar), at(10, 7, 10))
    }

    func testAsksAtNineTheNightBefore() {
        XCTAssertEqual(WakeUps.offerAt(for: plan(), now: at(9, 10), calendar: calendar), at(9, 21))
        XCTAssertNil(WakeUps.offerAt(for: plan(), now: at(9, 22), calendar: calendar), "too late to ask")
    }

    // MARK: - The chat

    func testFirstAnswerStartsTheChatAndPushesTheAlarmBack() {
        var wake = wake()
        XCTAssertEqual(WakeUps.reply(WakeUps.imUp, to: &wake, now: at(10, 7, 31), calendar: calendar),
                       .next(at(10, 7, 34)))
        XCTAssertEqual(wake.startedAt, at(10, 7, 31))
        XCTAssertEqual(wake.step, 1)
        // Miss the 7:34 check-in and it rings at 7:36, then every 3 minutes.
        XCTAssertEqual(WakeUps.alarmTimes(for: wake, now: at(10, 7, 31)).prefix(3),
                       [at(10, 7, 36), at(10, 7, 39), at(10, 7, 42)])
    }

    func testFiveMoreMinutesDoesNotCountAsBeingUp() {
        var wake = wake()
        _ = WakeUps.reply(WakeUps.fiveMore, to: &wake, now: at(10, 7, 31), calendar: calendar)
        XCTAssertEqual(wake.step, 0, "snoozing doesn't move me along")
        XCTAssertEqual(wake.nextPromptAt, at(10, 7, 34))
        XCTAssertEqual(WakeUps.level(of: wake), .tap)
    }

    func testGetsHarderAsIWakeUp() {
        XCTAssertEqual(WakeUps.level(step: 0), .tap)
        XCTAssertEqual(WakeUps.level(step: 2), .word)
        XCTAssertEqual(WakeUps.level(step: 4), .sentence)

        XCTAssertNotEqual(WakeUps.check("k", level: .word, earlier: []), .ok)
        XCTAssertEqual(WakeUps.check("good", level: .word, earlier: []), .ok)
        XCTAssertNotEqual(WakeUps.check("ok", level: .sentence, earlier: []), .ok)
        XCTAssertEqual(WakeUps.check("jeans and a hoodie", level: .sentence, earlier: []), .ok)
        XCTAssertNotEqual(WakeUps.check("Jeans and a hoodie!", level: .sentence, earlier: ["jeans and a hoodie"]), .ok,
                          "the same answer again doesn't count")
    }

    func testAnAnswerThatDoesNotCountKeepsTheSameQuestion() {
        var wake = wake()
        wake.step = 4
        wake.startedAt = at(10, 7, 31)
        wake.nextPromptAt = at(10, 7, 45)
        if case .tryAgain = WakeUps.reply("ok", to: &wake, now: at(10, 7, 45), calendar: calendar) {} else {
            XCTFail("a one-word answer at the sentence level shouldn't count")
        }
        XCTAssertEqual(wake.step, 4)
        XCTAssertEqual(wake.nextPromptAt, at(10, 7, 45), "the alarm stays where it was")
    }

    func testSaysByeOnlyAfterTheTimeIPickedAndRealAnswers() {
        var wake = wake(minutes: 20)
        let answers = [WakeUps.imUp, WakeUps.imUp, "good", "water", "jeans and a hoodie", "eggs and toast",
                       "grabbing coffee with Maya", "the waiting room first", "laundry and errands"]
        var now = at(10, 7, 30)
        var finishedAt: Date?
        for answer in answers {
            let outcome = WakeUps.reply(answer, to: &wake, now: now, calendar: calendar)
            if outcome == .finished { finishedAt = now; break }
            guard case .next(let next) = outcome else { return XCTFail("\(answer) should count") }
            now = next
        }
        let done = try? XCTUnwrap(finishedAt)
        XCTAssertNotNil(done)
        XCTAssertGreaterThanOrEqual(done ?? .distantPast, at(10, 7, 50), "stays the whole 20 minutes")
        XCTAssertTrue(WakeUps.alarmTimes(for: wake, now: now).isEmpty, "no more alarms once I'm up")
    }

    func testChecksLessOftenLaterAndWhileWalking() {
        XCTAssertEqual(WakeUps.interval(afterStep: 1, steps: nil), 3 * 60)
        XCTAssertEqual(WakeUps.interval(afterStep: 4, steps: nil), 5 * 60)
        XCTAssertEqual(WakeUps.interval(afterStep: 4, steps: 350), 7 * 60)
    }

    // MARK: - The alarm

    func testUnansweredAlarmKeepsRingingUntilThePlanStarts() {
        let early = wake(wakeAt: at(10, 7, 30), eventAt: at(10, 8, 30))
        let times = WakeUps.alarmTimes(for: early, now: at(9, 22))
        XCTAssertEqual(times.first, at(10, 7, 30))
        XCTAssertEqual(times.count, WakeUps.ringCount)
        XCTAssertEqual(times.prefix(6), [at(10, 7, 30), at(10, 7, 31), at(10, 7, 32), at(10, 7, 33), at(10, 7, 34),
                                         at(10, 7, 37)], "every minute at first, then every 3")

        let close = wake(wakeAt: at(10, 7, 30), eventAt: at(10, 7, 45))
        XCTAssertEqual(WakeUps.alarmTimes(for: close, now: at(9, 22)).last, at(10, 7, 43))
    }

    func testTheChatIsOnOnlyAfterTheAlarm() {
        let set = wake()
        XCTAssertNil(WakeUps.active([set], now: at(10, 7)))
        XCTAssertEqual(WakeUps.active([set], now: at(10, 7, 31))?.itemId, "doc")
        XCTAssertNil(WakeUps.active([set], now: at(10, 10)), "long after the plan")
    }

    // MARK: - Following the plan

    func testMovingThePlanMovesTheAlarm() {
        var moved = plan()
        moved.id = "doc"
        moved.startAt = at(10, 9, 30)
        let followed = WakeUps.follow([wake()], items: [moved], now: at(9, 22))
        XCTAssertEqual(followed.first?.wakeAt, at(10, 8, 30))
        XCTAssertEqual(followed.first?.eventAt, at(10, 9, 30))
    }

    func testDroppingThePlanTurnsItOffUnlessTheChatIsGoing() {
        var dropped = plan()
        dropped.id = "doc"
        dropped.status = .dropped
        XCTAssertTrue(WakeUps.follow([wake()], items: [dropped], now: at(9, 22)).isEmpty)

        var going = wake()
        going.startedAt = at(10, 7, 31)
        XCTAssertEqual(WakeUps.follow([going], items: [dropped], now: at(10, 7, 32)).count, 1)
    }

    // MARK: - Notifications

    func testNightBeforeAskAndDidYouMakeIt() {
        var doctor = plan()
        doctor.id = "doc"
        let offered = NotificationPlanner.plan(items: [doctor], now: TestClock.now, calendar: calendar)
        let offer = offered.first { $0.id == "wait.wakeoffer.doc" }
        XCTAssertEqual(offer?.fireDate, at(9, 21))
        XCTAssertEqual(offer?.category, .wakeOffer)
        XCTAssertEqual(offered.first { $0.kind == .checkIn }?.body, "Did it happen?")

        let set = NotificationPlanner.plan(items: [doctor], now: TestClock.now, calendar: calendar, wakeUps: ["doc"])
        XCTAssertNil(set.first { $0.id == "wait.wakeoffer.doc" }, "already set: don't ask")
        let after = set.first { $0.kind == .checkIn }
        XCTAssertEqual(after?.body, "Did you make it?")
        XCTAssertEqual(after?.category, .madeIt)
    }

    func testNoAskForAnAfternoonPlan() {
        var lunch = plan("Lunch", hour: 13)
        lunch.id = "lunch"
        let planned = NotificationPlanner.plan(items: [lunch], now: TestClock.now, calendar: calendar)
        XCTAssertFalse(planned.contains { $0.category == .wakeOffer })
    }

    // MARK: - Steps

    func testStepsGetAWordInTheNextQuestion() {
        XCTAssertNil(WakeUps.stepNote(total: nil, before: nil, step: 3), "no step counting")
        XCTAssertNil(WakeUps.stepNote(total: 0, before: nil, step: 1), "too early to nag")
        XCTAssertEqual(WakeUps.stepNote(total: 0, before: 0, step: 2), "You haven't taken a single step. Get up! 😤")
        XCTAssertEqual(WakeUps.stepNote(total: 12, before: 0, step: 3), "Only 12 steps so far. Get up! 😤")
        XCTAssertEqual(WakeUps.stepNote(total: 240, before: 90, step: 3), "You're moving, nice 👟 240 steps so far.")
        XCTAssertEqual(WakeUps.stepNote(total: 250, before: 240, step: 4), "You stopped moving 👀 Up you get.")
    }

    func testNextQuestionCarriesTheStepNote() {
        var wake = wake()
        wake.step = 1
        wake.startedAt = at(10, 7, 31)
        wake.stepsAt = 0
        _ = WakeUps.reply(WakeUps.imUp, to: &wake, steps: 0, now: at(10, 7, 34), calendar: calendar)
        XCTAssertTrue(wake.messages.last?.text.hasPrefix("You haven't taken a single step") ?? false)
        XCTAssertEqual(wake.stepsAt, 0)
    }

    // MARK: - What I'm doing

    func testUnderstandsWhatImDoingInEnglishAndSpanish() {
        XCTAssertEqual(WakeStatus.find(in: "doing my makeup rn"), .gettingReady)
        XCTAssertEqual(WakeStatus.find(in: "me estoy maquillando"), .gettingReady)
        XCTAssertEqual(WakeStatus.find(in: "en la ducha"), .shower)
        XCTAssertEqual(WakeStatus.find(in: "At my desk now"), .atDesk)
        XCTAssertEqual(WakeStatus.find(in: "logged on, first call at 9"), .atDesk)
        XCTAssertEqual(WakeStatus.find(in: "on my way!"), .leaving)
        XCTAssertEqual(WakeStatus.find(in: "Ya salí"), .leaving)
        XCTAssertEqual(WakeStatus.find(in: "brushing my teeth"), .teeth)
        XCTAssertEqual(WakeStatus.find(in: "running late omg"), .rushing)
        XCTAssertNil(WakeStatus.find(in: "repeating myself"), "whole words only")
        XCTAssertNil(WakeStatus.find(in: "jeans and a hoodie"))
        for status in WakeStatus.allCases {
            XCTAssertEqual(WakeStatus.find(in: status.chip), status, "the chip for \(status) reads as itself")
        }
    }

    func testShowerGetsOneTenMinutePass() {
        var wake = wake()
        _ = WakeUps.reply(WakeUps.imUp, to: &wake, now: at(10, 7, 31), calendar: calendar)
        XCTAssertEqual(WakeUps.reply("in the shower", to: &wake, now: at(10, 7, 34), calendar: calendar),
                       .next(at(10, 7, 44)))
        XCTAssertEqual(WakeUps.reply("shower again lol", to: &wake, now: at(10, 7, 44), calendar: calendar),
                       .next(at(10, 7, 49)), "only once: back to the usual 5 minutes")
    }

    func testAtMyDeskOrLeavingEndsIt() {
        var wake = wake()
        _ = WakeUps.reply(WakeUps.imUp, to: &wake, now: at(10, 7, 31), calendar: calendar)
        XCTAssertEqual(WakeUps.reply("at my desk now", to: &wake, now: at(10, 7, 34), calendar: calendar), .finished)
        XCTAssertTrue(WakeUps.alarmTimes(for: wake, now: at(10, 7, 34)).isEmpty)
    }

    func testSittingAtTheVanityIsNotNaggedAboutSteps() {
        var wake = wake()
        wake.step = 2
        wake.startedAt = at(10, 7, 31)
        wake.stepsAt = 0
        _ = WakeUps.reply("doing my makeup", to: &wake, steps: 0, now: at(10, 7, 40), calendar: calendar)
        let next = wake.messages.last { !$0.fromMe && $0.at > at(10, 7, 40) }
        XCTAssertFalse(next?.text.contains("Get up") ?? true)
        XCTAssertFalse(next?.text.contains("stopped moving") ?? true)
    }

    func testRushingMeansJustTaps() {
        var wake = wake()
        wake.step = 4
        wake.startedAt = at(10, 7, 31)
        _ = WakeUps.reply("running late!!", to: &wake, now: at(10, 7, 40), calendar: calendar)
        XCTAssertEqual(WakeUps.level(of: wake), .tap)
        XCTAssertEqual(wake.messages.last?.text, "Still going? 👍")
    }

    // MARK: - My choices

    func testJustWakeMeEndsAfterOneAnswer() {
        var wake = wake(minutes: 0)
        XCTAssertEqual(WakeUps.reply(WakeUps.imUp, to: &wake, now: at(10, 7, 31), calendar: calendar), .finished)
    }

    func testFiveMoreMinutesDoesNotEndJustWakeMe() {
        var wake = wake(minutes: 0)
        XCTAssertEqual(WakeUps.reply(WakeUps.fiveMore, to: &wake, now: at(10, 7, 31), calendar: calendar),
                       .next(at(10, 7, 34)))
    }

    func testInMyEarChecksEveryTwoMinutesAndRingsSooner() {
        var wake = wake()
        wake.strictness = .strict
        XCTAssertEqual(WakeUps.reply(WakeUps.imUp, to: &wake, now: at(10, 7, 31), calendar: calendar),
                       .next(at(10, 7, 33)))
        XCTAssertEqual(WakeUps.alarmTimes(for: wake, now: at(10, 7, 31)).prefix(2), [at(10, 7, 34), at(10, 7, 36)])
    }

    func testLightPushIsEasyGoing() {
        var wake = wake()
        wake.strictness = .light
        XCTAssertEqual(WakeUps.reply(WakeUps.imUp, to: &wake, now: at(10, 7, 31), calendar: calendar),
                       .next(at(10, 7, 38)))
        XCTAssertEqual(WakeUps.alarmTimes(for: wake, now: at(10, 7, 31)).first, at(10, 7, 42))
        XCTAssertEqual(wake.requiredSteps, 3)
    }

    func testTypingOnlyStartsWithWords() {
        XCTAssertEqual(WakeUps.level(step: 0, answers: .typingOnly), .word)
        XCTAssertEqual(WakeUps.level(step: 2, answers: .typingOnly), .sentence)
        var wake = wake()
        wake.answers = .typingOnly
        if case .tryAgain = WakeUps.reply("k", to: &wake, now: at(10, 7, 31), calendar: calendar) {} else {
            XCTFail("one letter isn't a word")
        }
    }

    // MARK: - Stop / the power button

    func testStoppingTheAlarmWithStayWithMeIsFiveMoreMinutes() {
        var wake = wake()
        wake.startedAt = at(10, 7, 31)
        wake.step = 2
        wake.nextPromptAt = at(10, 7, 40)
        // Missed the 7:40 check-in; the alarm rang at 7:42 and I hit "5 more min".
        XCTAssertTrue(WakeUps.stopped(&wake, now: at(10, 7, 42, 10)))
        XCTAssertNil(wake.finishedAt, "with Stay with me, stopping doesn't count")
        XCTAssertEqual(WakeUps.alarmTimes(for: wake, now: at(10, 7, 42, 10)).first, at(10, 7, 47, 10),
                       "nothing rings during the 5 minutes")
        // Answering clears it.
        _ = WakeUps.reply("good", to: &wake, now: at(10, 7, 43), calendar: calendar)
        XCTAssertNil(wake.ringAgainAt)
    }

    func testNothingComesBackOnceImUp() {
        var wake = wake(minutes: 0)
        _ = WakeUps.reply(WakeUps.imUp, to: &wake, now: at(10, 7, 31), calendar: calendar)
        XCTAssertFalse(WakeUps.stopped(&wake, now: at(10, 7, 32)))
    }

    // MARK: - Section 41: a quick alarm by default, End

    func testStayWithMeIsOffToStart() {
        XCTAssertEqual(WakeUp.defaultMinutes, 0)
        XCTAssertEqual(WakeUp.stayChoices, [5, 10, 15])
        XCTAssertEqual(WakeUp.firstStay, 5)
        XCTAssertTrue(wake(minutes: 0).isQuick)
        XCTAssertFalse(wake(minutes: 5).isQuick)
    }

    func testOldLengthsBecomeTheNewChoices() {
        XCTAssertEqual(WakeUp.clamped(0), 0)
        XCTAssertEqual(WakeUp.clamped(5), 5)
        XCTAssertEqual(WakeUp.clamped(7), 10)
        XCTAssertEqual(WakeUp.clamped(20), 15)
        XCTAssertEqual(WakeUp.clamped(30), 15)
    }

    func testShortStaysNeedFewerAnswers() {
        XCTAssertEqual(wake(minutes: 0).requiredSteps, 1)
        XCTAssertEqual(wake(minutes: 5).requiredSteps, 2)
        XCTAssertEqual(wake(minutes: 10).requiredSteps, 4)
        XCTAssertEqual(wake(minutes: 15).requiredSteps, 5)
    }

    func testFiveMinuteStayEndsAfterFiveMinutes() {
        var wake = wake(minutes: 5)
        var now = at(10, 7, 30)
        var finishedAt: Date?
        for answer in [WakeUps.imUp, WakeUps.imUp, "good", "water", "jeans"] {
            let outcome = WakeUps.reply(answer, to: &wake, now: now, calendar: calendar)
            if outcome == .finished { finishedAt = now; break }
            guard case .next(let next) = outcome else { return XCTFail("\(answer) should count") }
            now = next
        }
        XCTAssertEqual(finishedAt, at(10, 7, 36), "two check-ins after the first answer, then bye")
    }

    func testQuickAlarmStopIsImUp() {
        var wake = wake(minutes: 0)
        XCTAssertTrue(WakeUps.stopped(&wake, now: at(10, 7, 30, 20)))
        XCTAssertNotNil(wake.finishedAt)
        XCTAssertEqual(wake.messages.last?.text, WakeUps.upBye)
        XCTAssertTrue(WakeUps.alarmTimes(for: wake, now: at(10, 7, 30, 20)).isEmpty, "no more alarms")
    }

    func testQuickAlarmFiveMoreMinutes() {
        var wake = wake(minutes: 0)
        XCTAssertTrue(WakeUps.snoozed(&wake, now: at(10, 7, 30, 20)))
        XCTAssertNil(wake.finishedAt)
        XCTAssertEqual(WakeUps.alarmTimes(for: wake, now: at(10, 7, 30, 20)).first, at(10, 7, 35, 20))
    }

    func testEndStopsEverything() {
        var wake = wake(minutes: 10)
        guard case .next = WakeUps.reply(WakeUps.imUp, to: &wake, now: at(10, 7, 31), calendar: calendar) else {
            return XCTFail("should count")
        }
        WakeUps.end(&wake, now: at(10, 7, 32))
        XCTAssertEqual(wake.finishedAt, at(10, 7, 32))
        XCTAssertNil(wake.nextPromptAt)
        XCTAssertFalse(wake.messages.contains { !$0.fromMe && $0.at > at(10, 7, 32) }, "no question left to come")
        XCTAssertEqual(wake.messages.last?.text, WakeUps.upBye)
        XCTAssertTrue(WakeUps.alarmTimes(for: wake, now: at(10, 7, 32)).isEmpty)
    }

    func testProgressCountsMinutesSinceTheFirstAnswer() {
        var wake = wake(minutes: 5)
        XCTAssertNil(WakeUps.progress(wake, now: at(10, 7, 31)), "not before the first answer")
        wake.startedAt = at(10, 7, 31)
        XCTAssertEqual(WakeUps.progress(wake, now: at(10, 7, 34))?.done, 3)
        XCTAssertEqual(WakeUps.progress(wake, now: at(10, 7, 50))?.done, 5, "never past the length")
        XCTAssertNil(WakeUps.progress(self.wake(minutes: 0), now: at(10, 7, 31)))
    }

    func testOffersAreOnUnlessTurnedOff() {
        let defaults = UserDefaults(suiteName: "wake-offers-test")!
        defaults.removePersistentDomain(forName: "wake-offers-test")
        XCTAssertTrue(WakeUps.offers(defaults))
        defaults.set(false, forKey: WakeUps.offersKey)
        XCTAssertFalse(WakeUps.offers(defaults))
    }
}
