import UIKit
import XCTest
@testable import Wait

final class CaptureTests: XCTestCase {
    private let calendar = TestClock.calendar

    private func captured(
        _ title: String, kind: String = "task", precision: String = "none",
        date: String = "", time: String = "", endDate: String = "", endTime: String = "",
        partOfDay: String = "", firmness: String = "flexible", waitingOn: String = ""
    ) -> CapturedItem {
        CapturedItem(
            title: title, kind: kind, importance: "nice", firmness: firmness, precision: precision,
            date: date, time: time, endDate: endDate, endTime: endTime, partOfDay: partOfDay,
            waitingOn: waitingOn, note: "")
    }

    private func map(_ item: CapturedItem) -> Item? {
        CaptureMapper.item(from: item, calendar: calendar)
    }

    func testExactTimeWithEnd() {
        let item = map(captured("Pole workshops", kind: "plan", precision: "exact",
                                date: "2026-12-10", time: "19:00", endTime: "20:30"))
        XCTAssertEqual(item?.kind, .plan)
        XCTAssertEqual(item?.timePrecision, .exact)
        XCTAssertEqual(item?.startAt, TestClock.date(2026, 12, 10, 19))
        XCTAssertEqual(item?.endAt, TestClock.date(2026, 12, 10, 20, 30))
    }

    func testEndPastMidnightRollsOver() {
        let item = map(captured("Party", kind: "plan", precision: "exact",
                                date: "2026-12-10", time: "22:00", endTime: "01:00"))
        XCTAssertEqual(item?.endAt, TestClock.date(2026, 12, 11, 1))
    }

    func testDayPartOfDayAndRange() {
        XCTAssertEqual(map(captured("Ballet", precision: "day", date: "2026-12-12"))?.startAt, TestClock.day(12))

        let tonight = map(captured("Call mom", precision: "partOfDay", date: "2026-12-09", partOfDay: "evening"))
        XCTAssertEqual(tonight?.timePrecision, .partOfDay)
        XCTAssertEqual(tonight?.partOfDay, .evening)

        let trip = map(captured("Mexico", kind: "plan", precision: "range", date: "2026-12-20", endDate: "2026-12-27",
                                firmness: "locked"))
        XCTAssertEqual(trip?.timePrecision, .range)
        XCTAssertEqual(trip?.endAt, TestClock.day(27))
        XCTAssertEqual(trip?.firmness, .locked)
    }

    func testBadOrMissingTimesFallBackGently() {
        XCTAssertEqual(map(captured("Gym", precision: "exact", date: "2026-12-09", time: "6pm"))?.timePrecision, .day)
        XCTAssertEqual(map(captured("Clothes", precision: "day", date: ""))?.timePrecision, TimePrecision.none)
        XCTAssertNil(map(captured("   ")))
    }

    func testLoopsWaitAndOnlyPlansKeepFirmness() {
        let loop = map(captured("Photoshoot date", kind: "loop", waitingOn: "Priya"))
        XCTAssertEqual(loop?.status, .waiting)
        XCTAssertEqual(loop?.waitingOn, "Priya")

        XCTAssertEqual(map(captured("Rent", kind: "recurring", firmness: "locked"))?.firmness, .flexible)
        XCTAssertEqual(map(captured("Thing", kind: "weird"))?.kind, .task)
    }

    func testSensitiveCheck() {
        XCTAssertTrue(SensitiveCheck.looksSensitive("got my lab results back, call the doctor"))
        XCTAssertTrue(SensitiveCheck.looksSensitive("bank routing number is 1234"))
        XCTAssertFalse(SensitiveCheck.looksSensitive("dentist tomorrow at 3"))
    }

    // MARK: - Changing what I already have

    /// Stored, so every use in a test is the same item (same id).
    private let brunch: Item = {
        var item = Item(title: "Brunch with Maya")
        item.kind = .plan
        item.timePrecision = .exact
        item.startAt = TestClock.date(2026, 12, 12, 11)
        item.endAt = TestClock.date(2026, 12, 12, 13)
        return item
    }()

    private func plan(_ actions: [CaptureAction], summary: String = "", question: String = "") -> CaptureService.Plan {
        CaptureService.Plan(actions: actions, summary: summary, question: question)
    }

    func testAFriendsToDoIsSentNotSaved() {
        var forAngel = captured("Call the landlord", precision: "exact", date: "2026-12-10", time: "17:00")
        forAngel.forFriend = "Angel"
        let result = CaptureMapper.result(of: plan([
            CaptureAction(type: .create, item: forAngel),
            CaptureAction(type: .create, item: captured("Buy candles")),
        ], summary: "I'll send it to Angel."), context: [:], now: TestClock.date(2026, 12, 9, 10), calendar: calendar)
        XCTAssertEqual(result.created.map(\.title), ["Buy candles"])
        XCTAssertEqual(result.friendAsks.map(\.friendName), ["Angel"])
        XCTAssertEqual(result.friendAsks.first?.item.title, "Call the landlord")
        XCTAssertEqual(result.friendAsks.first?.item.timePrecision, .exact)
        XCTAssertFalse(result.isEmpty)
    }

    func testCapturedIsTheInverseOfItem() {
        let back = CaptureMapper.captured(from: brunch, calendar: calendar)
        XCTAssertEqual(back.precision, "exact")
        XCTAssertEqual(back.date, "2026-12-12")
        XCTAssertEqual(back.time, "11:00")
        XCTAssertEqual(back.endTime, "13:00")
        let again = map(back)
        XCTAssertEqual(again?.startAt, brunch.startAt)
        XCTAssertEqual(again?.endAt, brunch.endAt)

        let undated = CaptureMapper.captured(from: Item(title: "Clothes"), calendar: calendar)
        XCTAssertEqual(undated.precision, "none")
        XCTAssertEqual(undated.date, "")
    }

    func testContextSkipsPrivateDoneAndDeleted() {
        var secret = Item(title: "Therapy")
        secret.keepPrivate = true
        var done = Item(title: "Old thing")
        done.status = .done
        var gone = Item(title: "Deleted")
        gone.deletedAt = Date()
        let later = Item.on(20, "Later")
        let soon = Item.on(8, "Soon")
        let undated = Item(title: "Someday")

        let context = CaptureMapper.context(
            from: [secret, done, gone, later, undated, soon], calendar: calendar, now: TestClock.now)
        XCTAssertEqual(context.count, 3)
        XCTAssertEqual(context["i1"]?.title, "Soon")
        XCTAssertEqual(context["i2"]?.title, "Later")
        XCTAssertEqual(context["i3"]?.title, "Someday")
    }

    func testMoveWithKnockOnAndUnknownRefs() {
        var cake = Item.on(12, "Pick up the cake")
        cake.importance = .must
        cake.note = "Chocolate"
        let context = ["i1": brunch, "i2": cake]

        let result = CaptureMapper.result(of: plan([
            CaptureAction(type: .update, ref: "i1", item: captured(
                "Brunch with Maya", kind: "plan", precision: "exact", date: "2026-12-13", time: "11:00", endTime: "13:00")),
            CaptureAction(type: .update, ref: "i2", item: CapturedItem(
                title: "Pick up the cake", kind: "task", importance: "must", firmness: "flexible", precision: "day",
                date: "2026-12-11", time: "", endDate: "", endTime: "", partOfDay: "", waitingOn: "", note: "")),
            CaptureAction(type: .drop, ref: "i9", item: captured("Ghost")),
            CaptureAction(type: .create, item: captured("Buy candles")),
        ], summary: "Moved brunch to Sunday."), context: context, now: TestClock.date(2026, 12, 5, 14), calendar: calendar)

        XCTAssertEqual(result.summary, "Moved brunch to Sunday.")
        XCTAssertNil(result.question)
        XCTAssertEqual(result.created.map(\.title), ["Buy candles"])
        XCTAssertEqual(result.changes.count, 2)

        let movedBrunch = result.changes[0]
        XCTAssertEqual(movedBrunch.kind, .rescheduled)
        XCTAssertEqual(movedBrunch.after.id, brunch.id)
        XCTAssertEqual(movedBrunch.after.startAt, TestClock.date(2026, 12, 13, 11))
        XCTAssertEqual(movedBrunch.after.endAt, TestClock.date(2026, 12, 13, 13))
        XCTAssertEqual(movedBrunch.before.startAt, TestClock.date(2026, 12, 12, 11))

        let movedCake = result.changes[1]
        XCTAssertEqual(movedCake.after.startAt, TestClock.day(11))
        XCTAssertEqual(movedCake.after.note, "Chocolate")  // my notes survive
        XCTAssertEqual(movedCake.after.createdAt, cake.createdAt)
    }

    func testCompleteDropAndNoOpUpdate() {
        var snoozed = Item(title: "Wash the dishes")
        snoozed.timePrecision = .exact
        snoozed.startAt = TestClock.date(2026, 12, 5, 15, 3).addingTimeInterval(27)  // snoozes have seconds
        let landlord = Item(title: "Call the landlord")
        let dentist = brunch
        let context = ["i1": snoozed, "i2": landlord, "i3": dentist]
        let now = TestClock.date(2026, 12, 5, 16)

        let result = CaptureMapper.result(of: plan([
            CaptureAction(type: .update, ref: "i1", item: captured(
                "Wash the dishes", precision: "exact", date: "2026-12-05", time: "15:03")),
            CaptureAction(type: .complete, ref: "i2", item: captured("Call the landlord")),
            CaptureAction(type: .drop, ref: "i3", item: captured("Brunch with Maya", kind: "plan")),
            CaptureAction(type: .complete, ref: "i3", item: captured("Brunch with Maya", kind: "plan")),
        ]), context: context, now: now, calendar: calendar)

        XCTAssertEqual(result.changes.map(\.kind), [.completed, .dropped])  // no-op skipped; one change per item
        XCTAssertEqual(result.changes[0].after.status, .done)
        XCTAssertEqual(result.changes[0].after.completedAt, now)
        XCTAssertEqual(result.changes[1].after.status, .dropped)
        XCTAssertEqual(result.changes[1].before.status, .open)
    }

    func testUpdatingIntoALoopWaits() {
        let change = CaptureMapper.change(
            CaptureAction(type: .update, ref: "i1", item: captured("Hear back from Maya", kind: "loop", waitingOn: "Maya")),
            to: Item(title: "Ask Maya"), now: Date(), calendar: calendar)
        XCTAssertEqual(change?.kind, .edited)
        XCTAssertEqual(change?.after.status, .waiting)
        XCTAssertEqual(change?.after.waitingOn, "Maya")
    }

    func testDecodesActions() throws {
        let json = """
        {"type":"update","ref":"i3","title":"Brunch","kind":"plan","importance":"nice","firmness":"flexible",
         "precision":"day","date":"2026-12-13","time":"","endDate":"","endTime":"","partOfDay":"","waitingOn":"","note":""}
        """
        let action = try JSONDecoder().decode(CaptureAction.self, from: Data(json.utf8))
        XCTAssertEqual(action.type, .update)
        XCTAssertEqual(action.ref, "i3")
        XCTAssertEqual(action.item.date, "2026-12-13")
    }

    func testDescribesExistingItemsWithoutNotes() throws {
        var item = brunch
        item.note = "secret details"
        let data = try JSONEncoder().encode(ExistingItem(ref: "i1", item: item, calendar: calendar))
        let text = String(decoding: data, as: UTF8.self)
        XCTAssertFalse(text.contains("secret"))
        XCTAssertTrue(text.contains("\"time\":\"11:00\""))
    }

    // MARK: - Images

    func testImagesAreShrunkToJPEG() throws {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let photo = UIGraphicsImageRenderer(size: CGSize(width: 4032, height: 3024), format: format).image { context in
            UIColor.systemPink.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 4032, height: 3024))
        }
        let image = try XCTUnwrap(CaptureImage(photo))
        let sent = try XCTUnwrap(UIImage(data: image.jpeg))
        XCTAssertEqual(max(sent.size.width, sent.size.height), CaptureImage.maxSide)
        XCTAssertEqual(sent.size.width / sent.size.height, 4032.0 / 3024.0, accuracy: 0.01)
        XCTAssertLessThan(image.jpeg.count, 1_000_000)

        let small = UIGraphicsImageRenderer(size: CGSize(width: 300, height: 200), format: format).image { _ in }
        XCTAssertEqual(CaptureImage.resized(small, maxSide: CaptureImage.maxSide).size, CGSize(width: 300, height: 200))
    }

    // MARK: - Places, people, details

    func testPlacesAndPeopleComeThrough() {
        var event = captured("Nora's birthday dinner", kind: "plan", precision: "exact", date: "2026-12-11", time: "20:00")
        event.location = " Casa Mono, 52 Irving Pl "
        event.people = ["Nora", " Leo", "nora", ""]
        let item = map(event)
        XCTAssertEqual(item?.location, "Casa Mono, 52 Irving Pl")
        XCTAssertEqual(item?.people, ["Nora", "Leo"])

        let back = CaptureMapper.captured(from: item!, calendar: calendar)
        XCTAssertEqual(back.location, "Casa Mono, 52 Irving Pl")
        XCTAssertEqual(back.people, ["Nora", "Leo"])
        XCTAssertNil(map(captured("Call mom"))?.people)
    }

    func testAnUpdateNeverWipesMyPlaceOrPeople() {
        var dinner = brunch
        dinner.location = "Marlowe's"
        dinner.people = ["Maya"]
        let change = CaptureMapper.change(
            CaptureAction(type: .update, ref: "i1", item: captured(
                "Brunch with Maya", kind: "plan", precision: "exact", date: "2026-12-13", time: "11:00", endTime: "13:00")),
            to: dinner, now: Date(), calendar: calendar)
        XCTAssertEqual(change?.after.location, "Marlowe's")
        XCTAssertEqual(change?.after.people, ["Maya"])
        XCTAssertEqual(change?.kind, .rescheduled)
    }

    func testFindsTappableDetails() {
        let links = DetailLinks.find(
            location: "Casa Mono, 52 Irving Pl",
            note: "Phone: (917) 555-0188\nEmail: leo.r@gmail.com\nLink: https://casamononyc.com\nPrice: $45")
        XCTAssertEqual(links.map(\.kind), [.place, .phone, .email, .link])
        XCTAssertEqual(links[0].url.host, "maps.apple.com")
        XCTAssertEqual(links[1].url.absoluteString, "tel:9175550188")
        XCTAssertEqual(links[2].text, "leo.r@gmail.com")
        XCTAssertTrue(DetailLinks.find(location: "  ", note: "Bring: ID").isEmpty)
    }

    // MARK: - Questions

    func testAnswersComeWithTheirItemsAsTheyAreNow() {
        let cake = Item.on(6, "Pick up the cake")
        let context = ["i1": brunch, "i2": cake]
        var asked = plan([
            CaptureAction(type: .update, ref: "i1", item: captured(
                "Brunch with Maya", kind: "plan", precision: "exact", date: "2026-12-12", time: "12:00", endTime: "14:00")),
        ])
        asked.answer = "Brunch with Maya at 12 PM, then the cake."
        asked.answerRefs = ["i1", "i9", "i2", "i1"]

        let result = CaptureMapper.result(of: asked, context: context, now: TestClock.date(2026, 12, 5, 14), calendar: calendar)
        XCTAssertEqual(result.answer, "Brunch with Maya at 12 PM, then the cake.")
        XCTAssertEqual(result.answerItems.map(\.title), ["Brunch with Maya", "Pick up the cake"])  // unknown and repeated refs skipped
        XCTAssertEqual(result.answerItems.first?.startAt, TestClock.date(2026, 12, 12, 12))  // shows the change just made
    }

    func testAQuestionAloneChangesNothing() {
        var asked = plan([])
        asked.answer = "Nothing on your list for tomorrow ✨"
        let result = CaptureMapper.result(of: asked, context: [:], now: Date(), calendar: calendar)
        XCTAssertTrue(result.isEmpty)
        XCTAssertNotNil(result.answer)
        XCTAssertTrue(result.answerItems.isEmpty)
    }

    // MARK: - Chat memory

    @MainActor
    func testChatHistoryPairsWhatISaidWithWhatWaitDid() {
        let chat = ChatSession()
        chat.append(.mine(text: "the meeting moved to thursday", images: []))
        chat.append(.reply(CaptureResult(
            created: [], changes: [], summary: nil, question: "Which meeting: pole or work?"), undone: false))
        chat.append(.mine(text: "oops", images: []))
        chat.append(.failed("You're offline.", retry: nil))
        chat.append(.mine(text: "", images: [UIImage()]))
        chat.append(.reply(CaptureResult(
            created: [Item(title: "Pole showcase")], changes: [], summary: "Added the Pole showcase.", question: nil),
            undone: true))

        let history = chat.history
        XCTAssertEqual(history.count, 2)  // the failed one isn't a turn
        XCTAssertEqual(history[0].said, "the meeting moved to thursday")
        XCTAssertEqual(history[0].replied, "Which meeting: pole or work?")
        XCTAssertEqual(history[1].said, "(shared an image)")
        XCTAssertTrue(history[1].replied.contains("Added the Pole showcase."))
        XCTAssertTrue(history[1].replied.contains("Undo"))

        chat.startFreshIfStale(now: Date().addingTimeInterval(3 * 60 * 60))
        XCTAssertTrue(chat.messages.isEmpty)
    }

    // MARK: - "Remind me to…" with no when

    func testReminderWithNoWhenAsksBeforeScheduling() {
        let now = TestClock.date(2026, 12, 5, 10)
        let result = CaptureMapper.result(
            of: plan([CaptureAction(type: .create, item: captured("Give Alex his earphones back"))]),
            context: [:], schedule: [], said: "Remind me to give Alex his earphones back", now: now, calendar: calendar)
        let item = result.created.first
        XCTAssertEqual(item?.importance, .must)  // never Someday
        XCTAssertNil(item?.startAt)              // not booked yet
        XCTAssertTrue(result.pickedTimes.isEmpty)
        XCTAssertNotNil(result.whenChoices[item?.id ?? ""])  // Today / This weekend / Find me a time
        XCTAssertEqual(result.question, CaptureMapper.askWhenQuestion)
    }

    func testToDoWithNoDateGoesToAnytimeAndOffersADay() {
        let now = TestClock.date(2026, 12, 5, 10)
        var must = captured("Call the landlord")
        must.importance = "must"
        let result = CaptureMapper.result(
            of: plan([CaptureAction(type: .create, item: must)]),
            context: [:], schedule: [], said: "call the landlord", now: now, calendar: calendar)
        let item = result.created.first
        XCTAssertNil(item?.startAt)  // no surprise time
        XCTAssertTrue(result.pickedTimes.isEmpty)
        XCTAssertNotNil(result.whenChoices[item?.id ?? ""])
        XCTAssertNil(result.question)
    }

    func testReminderWords() {
        XCTAssertTrue(CaptureMapper.asksToBeReminded("Remind me to call mom"))
        XCTAssertTrue(CaptureMapper.asksToBeReminded("recuérdame pagar el cable"))
        XCTAssertFalse(CaptureMapper.asksToBeReminded("remind me someday to learn piano"))
        XCTAssertFalse(CaptureMapper.asksToBeReminded("clean the closet"))
    }

    // MARK: Talking it through

    func testThinkingOnlyProposesAndSavesNothingElse() {
        let now = TestClock.date(2026, 12, 5, 10)
        var talk = plan([CaptureAction(type: .create, item: captured("Gym"))], summary: "Added gym")
        talk.thinking = true
        talk.choices = ["Both", "Just study", "Gym tomorrow", "A fourth"]
        talk.answer = "Short gym first so you're awake for studying:"
        talk.remember = [RememberWire(text: "Likes the gym in the evening")]
        let result = CaptureMapper.result(of: talk, context: [:], schedule: [], now: now, calendar: calendar)
        XCTAssertTrue(result.proposal)
        XCTAssertEqual(result.created.map(\.title), ["Gym"])
        XCTAssertEqual(result.choices, ["Both", "Just study", "Gym tomorrow"])
        XCTAssertTrue(result.remembered.isEmpty)  // nothing happens until Add these
        XCTAssertNil(result.summary)
        XCTAssertNotNil(result.answer)
    }

    func testThinkingWithNoPlanYetIsJustTalk() {
        var talk = plan([])
        talk.thinking = true
        talk.answer = "You're free 6 to 10 tonight. Gym, study, or both?"
        talk.choices = ["Both"]
        let result = CaptureMapper.result(of: talk, context: [:], now: TestClock.date(2026, 12, 5, 10), calendar: calendar)
        XCTAssertFalse(result.proposal)
        XCTAssertTrue(result.isEmpty)
        XCTAssertEqual(result.choices, ["Both"])
    }

    func testAPosterAloneAsksWithTapsAndAddsNothing() {
        var ask = plan([])
        ask.answer = "Winter Pole Showcase, Sat Jan 10 at 7 PM at The Loft · $15. Are you going?"
        ask.choices = ["Going", "Maybe", "Just save it"]
        let result = CaptureMapper.result(of: ask, context: [:], now: TestClock.date(2026, 12, 5, 10), calendar: calendar)
        XCTAssertTrue(result.isEmpty)
        XCTAssertFalse(result.proposal)
        XCTAssertEqual(result.choices, ["Going", "Maybe", "Just save it"])
    }

    func testChoicesNeedSomethingToAnswer() {
        var quiet = plan([CaptureAction(type: .create, item: captured("Gym"))], summary: "Added gym")
        quiet.choices = ["Going"]
        let result = CaptureMapper.result(of: quiet, context: [:], now: TestClock.date(2026, 12, 5, 10), calendar: calendar)
        XCTAssertTrue(result.choices.isEmpty)
    }

    @MainActor
    func testLongerChatsKeepEightTurnsAndShortenOlderOnes() {
        let long = String(repeating: "a", count: 500)
        let turns = (0..<10).map { CaptureService.Turn(said: "said \($0)", replied: long) }
        let sent = ChatSession.trimmed(turns)
        XCTAssertEqual(sent.count, ChatSession.turnsSent)
        XCTAssertEqual(sent.first?.said, "said 2")
        XCTAssertEqual(sent.first?.replied.count, ChatSession.olderReplyLength + 1)  // + "…"
        XCTAssertEqual(sent.last?.replied, long)  // the latest stay whole
    }

    @MainActor
    func testALongPasteIsShortenedOnceSomethingNewerIsSaid() {
        let pasted = String(repeating: "b", count: 10_000)
        let turns = [CaptureService.Turn(said: pasted, replied: "ok"), CaptureService.Turn(said: pasted, replied: "ok")]
        let sent = ChatSession.trimmed(turns)
        XCTAssertEqual(sent.first?.said.count, ChatSession.olderSaidLength + 1)  // + "…"
        XCTAssertEqual(sent.last?.said, pasted)  // the latest goes whole
    }

    func testTooLongSaysWhatEachPlanTakes() {
        let free = CaptureService.CaptureError.tooLong(limit: CaptureService.freeCharLimit).errorDescription
        XCTAssertEqual(free, CaptureService.CaptureError.freeTooLongText)
        let paid = CaptureService.CaptureError.tooLong(limit: CaptureService.paidCharLimit).errorDescription
        XCTAssertTrue(paid?.contains("3,000 words") == true)
    }

    @MainActor
    func testAProposalIsDescribedAsNotAddedYet() {
        var result = CaptureResult(created: [Item(title: "Gym")], changes: [], summary: nil, question: nil)
        result.proposal = true
        result.answer = "Gym first?"
        let said = ChatSession.describe(result, undone: false)
        XCTAssertTrue(said.contains("Proposed, not added yet: Gym"))
    }
}
