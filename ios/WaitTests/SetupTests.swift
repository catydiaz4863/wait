import XCTest
@testable import Wait

final class SetupTests: XCTestCase {
    private var defaults: UserDefaults!
    private let suite = "SetupTests"

    override func setUp() {
        super.setUp()
        defaults = UserDefaults(suiteName: suite)
        defaults.removePersistentDomain(forName: suite)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suite)
        super.tearDown()
    }

    func testFreshStartIsOnlyForPeopleWhoDidTheNewSetup() {
        // Set up before (TestFlight testers): no hints, no starter card.
        XCTAssertFalse(FreshStart.isOn(defaults))
        FreshStart.begin(defaults)
        XCTAssertTrue(FreshStart.isOn(defaults))
        defaults.set(true, forKey: FirstVisitHint.Place.lists.key)
        defaults.set(true, forKey: SetupAnswers.notificationsOffKey)
        // Signed out: the next person starts over.
        SetupAnswers.reset(defaults)
        XCTAssertFalse(FreshStart.isOn(defaults))
        XCTAssertFalse(defaults.bool(forKey: FirstVisitHint.Place.lists.key))
        XCTAssertFalse(defaults.bool(forKey: SetupAnswers.notificationsOffKey))
    }

    func testEveryTabHasAHint() {
        for place in FirstVisitHint.Place.allCases {
            XCTAssertFalse(place.title.isEmpty)
            XCTAssertFalse(place.text(challenges: false).isEmpty)
        }
        XCTAssertTrue(FirstVisitHint.Place.habits.text(challenges: true).contains("Challenge a friend"))
        XCTAssertFalse(FirstVisitHint.Place.habits.text(challenges: false).contains("Challenge"))
    }

    func testUnansweredBehavesLikeBefore() {
        let answers = SetupAnswers.current(defaults)
        XCTAssertEqual(answers, SetupAnswers())
        let rules = answers.notificationRules
        XCTAssertEqual(rules.briefHour, 8)
        XCTAssertEqual(rules.quietStartHour, 22)
        XCTAssertEqual(rules.planning, .inBetween)
        XCTAssertEqual(answers.resurfaceRules.niceIntervals, [7, 14, 14])
        XCTAssertEqual(answers.day.debriefHour, 18)
        XCTAssertFalse(answers.areasOn)
    }

    func testNightOwlMovesTheDayLater() {
        let rules = SetupAnswers(day: .nightOwl).notificationRules
        XCTAssertEqual(rules.briefHour, 10)
        XCTAssertEqual(rules.sweepHour, 22)
        // Quiet from 12:30 AM to 9:30 AM: 1 AM is quiet, 11 PM isn't.
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let day = Date(timeIntervalSince1970: 0)
        XCTAssertTrue(rules.isQuiet(day.addingTimeInterval(3600), calendar: calendar))
        XCTAssertFalse(rules.isQuiet(day.addingTimeInterval(23 * 3600), calendar: calendar))
    }

    func testMessyGetsFewerPings() {
        let messy = SetupAnswers(planning: .messy)
        let hourly = SetupAnswers(planning: .byTheHour)
        XCTAssertGreaterThan(messy.resurfaceRules.niceIntervals[0], hourly.resurfaceRules.niceIntervals[0])
        XCTAssertGreaterThan(messy.resurfaceRules.mustEvery, hourly.resurfaceRules.mustEvery)
        XCTAssertEqual(messy.notificationRules.planning, .messy)
        XCTAssertEqual(hourly.notificationRules.planning, .byTheHour)
    }

    func testSchoolOrWorkTurnsOnAreasAndSaves() {
        let answers = SetupAnswers(planning: .messy, plate: [.life, .school], starters: [.groceries], day: .early)
        XCTAssertTrue(answers.areasOn)
        SetupAnswers.save(answers, defaults)
        XCTAssertEqual(SetupAnswers.current(defaults), answers)
        XCTAssertTrue(defaults.bool(forKey: SetupAnswers.doneKey))
        XCTAssertTrue(defaults.bool(forKey: Areas.enabledKey))
        XCTAssertEqual(Rhythm.savedHours(defaults), Slotting.Window(start: 6 * 60, end: 21 * 60))

        // Signing out: the next person starts over.
        SetupAnswers.reset(defaults)
        XCTAssertFalse(defaults.bool(forKey: SetupAnswers.doneKey))
        XCTAssertFalse(defaults.bool(forKey: Areas.enabledKey))
        XCTAssertNil(Rhythm.savedHours(defaults))
        XCTAssertEqual(SetupAnswers.current(defaults), SetupAnswers())
    }

    func testRegularDayKeepsLearnedHours() {
        SetupAnswers.save(SetupAnswers(day: .regular), defaults)
        XCTAssertNil(Rhythm.savedHours(defaults))
    }

    func testScheduleAddsWorkOrSchoolToThePlate() {
        SetupAnswers.addToPlate(.work, defaults)
        XCTAssertEqual(SetupAnswers.current(defaults).plate, [.life, .work])
        XCTAssertTrue(defaults.bool(forKey: Areas.enabledKey))
        SetupAnswers.addToPlate(.school, defaults)
        SetupAnswers.addToPlate(.personal, defaults)
        XCTAssertEqual(SetupAnswers.current(defaults).plate, [.life, .work, .school])
    }

    func testChipsOnlyShowWhatsOnThePlate() {
        XCTAssertEqual(AreaFilter.areas(for: [.life]), [.personal])
        XCTAssertEqual(AreaFilter.areas(for: [.life, .work]), [.personal, .work])
        XCTAssertEqual(AreaFilter.areas(for: [.life, .school, .work]), [.personal, .school, .work])
    }
}
