import XCTest
@testable import Wait

/// Month's squares: one emoji and one word for the day's main thing, which I can change.
final class MonthPeekTests: XCTestCase {
    private func plan(_ title: String, people: [String]? = nil) -> Item {
        var item = Item.on(27, title)
        item.kind = .plan
        item.people = people
        return item
    }

    func testPicksTheThingThatStandsOut() {
        var gym = plan("Gym")
        gym.repeatRule = RepeatRule(unit: .week)
        let dinner = plan("Dinner with Maya")
        let laundry = Item.on(27, "Laundry")
        let peek = MonthPeek.peek([gym, dinner, laundry])
        XCTAssertEqual(peek?.item.title, "Dinner with Maya")
        XCTAssertEqual(peek?.emoji, "🍝")
        XCTAssertEqual(peek?.word, "Maya")
        XCTAssertEqual(peek?.more, 2)
        XCTAssertEqual(peek?.pinned, false)
    }

    func testBigDaysWinAndDoneThingsSink() {
        let birthday = plan("Mom's birthday")
        let coffee = plan("Coffee with Lu")
        XCTAssertEqual(MonthPeek.pick([coffee, birthday])?.title, "Mom's birthday")

        var doneDinner = plan("Dinner with Maya")
        doneDinner.status = .done
        XCTAssertEqual(MonthPeek.pick([doneDinner, Item.on(27, "Laundry")])?.title, "Laundry")
    }

    func testMyPickWinsWhileItsStillThere() {
        let gym = plan("Gym")
        let dinner = plan("Dinner with Maya")
        let peek = MonthPeek.peek([gym, dinner], pinned: gym.id)
        XCTAssertEqual(peek?.item.id, gym.id)
        XCTAssertEqual(peek?.pinned, true)
        // Picked something that's gone from the day: back to wait.'s pick.
        XCTAssertEqual(MonthPeek.pick([gym, dinner], pinned: "gone")?.id, dinner.id)
        XCTAssertNil(MonthPeek.peek([]))
    }

    func testWorkDaysSayWork() {
        var shift = Item.on(27, "Shift")
        shift.area = .work
        XCTAssertEqual(MonthPeek.word(for: shift), "Work")
        XCTAssertEqual(MonthPeek.emoji(for: shift), "💼")
        var meeting = Item.on(27, "Standup")
        meeting.area = .work
        XCTAssertEqual(MonthPeek.emoji(for: meeting), "💼")
    }

    func testEmojiAndWord() {
        XCTAssertEqual(MonthPeek.emoji(for: plan("Posada 🎄")), "🎄")
        XCTAssertEqual(MonthPeek.word(for: plan("Posada 🎄")), "Posada")
        XCTAssertEqual(MonthPeek.emoji(for: plan("Go to the gym")), "💪")
        XCTAssertEqual(MonthPeek.word(for: plan("Go to the gym")), "Gym")
        XCTAssertEqual(MonthPeek.emoji(for: plan("Update resume")), "📅")
        XCTAssertEqual(MonthPeek.emoji(for: plan("Brunch")), "🥞")
        XCTAssertEqual(MonthPeek.word(for: plan("Dinner", people: ["Leo"])), "Leo")
        XCTAssertEqual(MonthPeek.emoji(for: plan("Hang", people: ["Leo"])), "👋")
        XCTAssertEqual(MonthPeek.word(for: plan("Picnic", people: ["Leo"])), "Picnic")
        XCTAssertEqual(MonthPeek.emoji(for: Item.on(27, "Laundry")), "🧺")
        XCTAssertEqual(MonthPeek.withName("Coffee w/ Lu & Sam"), "Lu")
        XCTAssertNil(MonthPeek.withName("Play with clay"))
    }

    /// Whole words, most specific first, and 💼 only for work.
    func testEmojiGuessesDontMisfire() {
        let cases: [(String, String)] = [
            ("Book club meeting", "📖"), ("Baby shower", "🍼"), ("Bridal shower for Ana", "💐"),
            ("Nail appointment", "💅"), ("Dr. Patel", "🩺"), ("Dentist cleaning", "🦷"), ("House cleaning", "🧺"),
            ("H-E-B run", "🛒"), ("HEB", "🛒"), ("Kwanzaa", "🕯️"), ("Avengers movie", "🎬"),
            ("Brunch", "🥞"), ("Christmas Eve dinner", "🎁"), ("Mom's b-day", "🎂"), ("Wake up early", "📅"),
            ("Shower", "📅"), ("Team meeting", "📅"), ("Work meeting", "💼"), ("Yard work", "🌱"),
        ]
        for (title, emoji) in cases {
            XCTAssertEqual(MonthPeek.emoji(for: plan(title)), emoji, title)
        }
        var club = plan("Book club meeting", people: ["Lesley"])
        XCTAssertEqual(MonthPeek.word(for: club), "Book club")
        club.repeatRule = RepeatRule(unit: .week)
        XCTAssertEqual(MonthPeek.emoji(for: club), "📖")
    }

    func testHabitsShowOnlyWhenOnMyCalendarAndRankLow() {
        var gym = Habit(name: "Gym")
        gym.emoji = "🏋️"
        gym.usualStart = 18 * 60
        gym.usualEnd = 19 * 60
        gym.onCalendar = true
        var reading = gym
        reading.id = "reading"
        reading.name = "Read"
        reading.onCalendar = false
        let from = TestClock.day(27)
        let usuals = Habits.usualTimes([gym, reading], from: from, to: TestClock.day(28), calendar: TestClock.calendar)
        let habits = MonthPeek.habitItems(usuals)
        XCTAssertEqual(habits.map(\.title), ["Gym 🏋️"])
        XCTAssertTrue(MonthPeek.isHabit(habits[0]))
        XCTAssertEqual(MonthPeek.emoji(for: habits[0]), "🏋️")
        XCTAssertEqual(MonthPeek.word(for: habits[0]), "Gym")
        // A to-do beats a habit; alone, the habit shows.
        XCTAssertEqual(MonthPeek.pick(habits + [Item.on(27, "Laundry")])?.title, "Laundry")
        XCTAssertEqual(MonthPeek.pick(habits)?.title, "Gym 🏋️")
    }

    func testPinsAreKeptPerDay() {
        let defaults = UserDefaults(suiteName: "MonthPeekTests")!
        defaults.removePersistentDomain(forName: "MonthPeekTests")
        let pins = MonthPeek.Pins(defaults: defaults)
        let calendar = TestClock.calendar
        pins.pin("dinner", on: TestClock.day(27), calendar: calendar)
        XCTAssertEqual(pins.pinned(on: TestClock.day(27), calendar: calendar), "dinner")
        XCTAssertNil(pins.pinned(on: TestClock.day(28), calendar: calendar))
        pins.pin(nil, on: TestClock.day(27), calendar: calendar)
        XCTAssertNil(pins.pinned(on: TestClock.day(27), calendar: calendar))
    }
}
