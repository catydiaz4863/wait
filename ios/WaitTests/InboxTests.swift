import XCTest
@testable import Wait

final class InboxTests: XCTestCase {
    private var calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()
    private lazy var now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 17, hour: 9))!

    private func at(day: Int, hour: Int) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour))!
    }

    private func ask(_ id: String, _ title: String, start: Date?) -> FriendAsk {
        FriendAsk(id: id, person: "sam", name: "Sam", title: title,
                  startsAt: start.map(FriendAsk.wireDate), precision: "exact", state: .asked)
    }

    func testWhatMattersTodayComesFirstThenWhenYouCanThenRequests() {
        var dentist = Item(title: "Dentist with Mia")
        dentist.startAt = at(day: 17, hour: 15)
        dentist.timePrecision = .exact
        dentist.importance = .must
        let candy = Item(title: "Buy candy")
        let entries = Inbox.entries(
            requests: [Friends.Friend(id: "priya", name: "Priya")], invites: [],
            asks: [ask("a1", "Grab dog food", start: at(day: 17, hour: 18)), ask("a2", "Book a table", start: at(day: 20, hour: 19))],
            saved: [candy, dentist], now: now, calendar: calendar)
        XCTAssertEqual(entries.map { Inbox.title($0) }, ["Dentist with Mia", "Grab dog food", "Book a table", "Buy candy", "Priya"])
        XCTAssertEqual(entries.map(\.group), [.today, .today, .whenYouCan, .whenYouCan, .requests])
        XCTAssertEqual(Inbox.firstUp(entries, calendar: calendar)?.hasPrefix("First up: Dentist with Mia, "), true)
    }

    func testAnswersAndDoneThingsLeave() {
        var done = Item(title: "Pay rent")
        done.status = .done
        var answered = ask("a1", "Grab dog food", start: nil)
        answered.state = .added
        let entries = Inbox.entries(requests: [], invites: [], asks: [answered], saved: [done], now: now, calendar: calendar)
        XCTAssertTrue(entries.isEmpty)
    }

    func testLaterKeepsItOffHomeButInTheInbox() {
        let entries = Inbox.entries(requests: [], invites: [],
                                    asks: [ask("a1", "One", start: nil), ask("a2", "Two", start: nil)],
                                    saved: [], now: now, calendar: calendar)
        let top = Inbox.top(entries, later: ["ask-a1"])
        XCTAssertEqual(top.map(\.id), ["ask-a2"])
        XCTAssertEqual(entries.count, 2)
    }

    func testMarkAllReadOnlyClearsTheNumber() {
        let defaults = UserDefaults(suiteName: "InboxTests")!
        defaults.removePersistentDomain(forName: "InboxTests")
        let entries = Inbox.entries(requests: [Friends.Friend(id: "priya", name: "Priya")], invites: [],
                                    asks: [], saved: [], now: now, calendar: calendar)
        XCTAssertEqual(Inbox.unread(entries, read: Inbox.readIds(defaults)), 1)
        Inbox.later("ask-gone", defaults)
        Inbox.markRead(entries, defaults)
        XCTAssertEqual(Inbox.unread(entries, read: Inbox.readIds(defaults)), 0)
        XCTAssertTrue(Inbox.laterIds(defaults).isEmpty, "Laters for things no longer waiting are forgotten")
        XCTAssertEqual(entries.count, 1, "Nothing is removed")
        defaults.removePersistentDomain(forName: "InboxTests")
    }

    func testSavingMyOwnThing() {
        let defaults = UserDefaults(suiteName: "InboxTests.saved")!
        defaults.removePersistentDomain(forName: "InboxTests.saved")
        Inbox.save("item-1", defaults)
        XCTAssertEqual(Inbox.savedIds(defaults), ["item-1"])
        Inbox.unsave("item-1", defaults)
        XCTAssertTrue(Inbox.savedIds(defaults).isEmpty)
        Inbox.save("item-2", defaults)
        Inbox.reset(defaults)
        XCTAssertTrue(Inbox.savedIds(defaults).isEmpty)
    }

    // MARK: - Undo

    private func savedEntry(_ item: Item) -> InboxEntry {
        Inbox.entries(requests: [], invites: [], asks: [], saved: [item], now: now, calendar: calendar)[0]
    }

    @MainActor
    func testUndoMeansTheNoIsNeverSent() async throws {
        let state = InboxState.shared
        Inbox.reset()
        defer { Inbox.reset(); state.reload(); state.seconds = 3 }
        state.reload()
        state.seconds = 0.05
        let candy = Item(title: "Buy candy")
        state.save(candy)
        let entry = savedEntry(candy)

        state.sayNo([entry])
        XCTAssertEqual(state.undo?.text, "Said no to Buy candy")
        XCTAssertTrue(state.pendingNo.contains(entry.id), "Hidden while the pill is up")
        state.undoLast()
        XCTAssertNil(state.undo)
        XCTAssertTrue(state.pendingNo.isEmpty)

        try await Task.sleep(for: .seconds(0.2))
        XCTAssertTrue(Inbox.savedIds().contains(candy.id), "Undo kept it")
    }

    @MainActor
    func testTheNoGoesThroughWhenThePillIsGone() async throws {
        let state = InboxState.shared
        Inbox.reset()
        defer { Inbox.reset(); state.reload(); state.seconds = 3 }
        state.reload()
        state.seconds = 0.05
        let candy = Item(title: "Buy candy")
        state.save(candy)

        state.sayNo([savedEntry(candy)])
        XCTAssertTrue(Inbox.savedIds().contains(candy.id), "Nothing happens yet")
        try await Task.sleep(for: .seconds(0.3))
        XCTAssertNil(state.undo)
        XCTAssertFalse(Inbox.savedIds().contains(candy.id))
        XCTAssertTrue(state.pendingNo.isEmpty)
    }

    @MainActor
    func testUndoLaterPutsItBackOnTheFold() {
        let state = InboxState.shared
        Inbox.reset()
        defer { Inbox.reset(); state.reload(); state.seconds = 3 }
        state.reload()
        let entry = savedEntry(Item(title: "Buy candy"))

        state.putOff(entry)
        XCTAssertTrue(state.later.contains(entry.id))
        XCTAssertEqual(state.undo?.text, "Buy candy moved to the inbox")
        state.undoLast()
        XCTAssertFalse(state.later.contains(entry.id))
        XCTAssertFalse(Inbox.laterIds().contains(entry.id))
    }

    // MARK: - News

    private func plan(_ id: String, mine: Bool = true, angel: String) -> Share {
        Share(id: id, kind: .event, createdBy: mine ? "cat" : "maya", myStatus: "going",
              members: [Share.Member(id: "cat", name: "Cat", status: "going", me: true),
                        Share.Member(id: "maya", name: "Maya", status: "going", me: false),
                        Share.Member(id: "angel", name: "Angel", status: angel, me: false)],
              nudgesForMe: [], myNudges: [], event: nil, listName: "Secret Santa")
    }

    func testFriendsAnswersAreNews() {
        let did = FriendAsk(id: "a1", person: "sam", name: "Sam", title: "Grab dog food", startsAt: nil, precision: "day", state: .done)
        let waiting = FriendAsk(id: "a2", person: "sam", name: "Sam", title: "Book a table", startsAt: nil, precision: "day", state: .asked)
        let news = Inbox.newsCandidates(shares: [plan("s1", angel: "going"), plan("s2", angel: "invited")], asksFromMe: [did, waiting])
        XCTAssertEqual(news.map(\.sentence), [
            "👍 Maya is in for Secret Santa", "👍 Angel is in for Secret Santa",
            "👍 Maya is in for Secret Santa", "✅ Sam did Grab dog food",
        ])
        // On Maya's plan, Maya made it: only Angel's answer is news.
        let hers = Inbox.newsCandidates(shares: [plan("s3", mine: false, angel: "declined")], asksFromMe: [])
        XCTAssertEqual(hers.map(\.sentence), ["👋 Angel can't make Secret Santa"])
    }

    func testNewsIsQuietOnUpdateThenShowsForTwoDays() {
        let defaults = UserDefaults(suiteName: "InboxNewsTests")!
        defaults.removePersistentDomain(forName: "InboxNewsTests")
        let old = Inbox.newsCandidates(shares: [plan("s1", angel: "going")], asksFromMe: [])
        XCTAssertTrue(Inbox.news(old, now: now, defaults).isEmpty, "What was already there counts as old")

        let fresh = Inbox.newsCandidates(shares: [plan("s1", angel: "declined")], asksFromMe: [])
        let shown = Inbox.news(fresh, now: now, defaults)
        XCTAssertEqual(shown.map(\.sentence), ["👋 Angel can't make Secret Santa"])
        XCTAssertEqual(shown.first?.when, now)
        XCTAssertEqual(Inbox.news(fresh, now: now.addingTimeInterval(86_400), defaults).count, 1)
        XCTAssertTrue(Inbox.news(fresh, now: now.addingTimeInterval(3 * 86_400), defaults).isEmpty, "Clears itself")

        Inbox.clearNews(shown[0].id, defaults)
        XCTAssertTrue(Inbox.news(fresh, now: now, defaults).isEmpty)
        Inbox.reset(defaults)
        XCTAssertNil(defaults.dictionary(forKey: Inbox.newsKey))
    }

    func testNothingYetDoesntCountAsSeeingIt() {
        let defaults = UserDefaults(suiteName: "InboxNewsEmpty")!
        defaults.removePersistentDomain(forName: "InboxNewsEmpty")
        XCTAssertTrue(Inbox.news([], now: now, defaults).isEmpty)
        XCTAssertNil(defaults.dictionary(forKey: Inbox.newsKey), "Waits until there's something to mark as old")
    }

    func testFaceLetterAndColorStayTheSame() {
        XCTAssertEqual(FriendFace.initial(" angel"), "A")
        XCTAssertEqual(FriendFace.color(for: "angel"), FriendFace.color(for: "angel"))
        XCTAssertNotNil(FriendFace.imageData(id: "no-picture-here", name: "Angel"))
    }
}
