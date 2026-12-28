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
        let entries = Inbox.entries(
            requests: [Friends.Friend(id: "priya", name: "Priya")], invites: [],
            asks: [ask("a2", "Book a table", start: at(day: 20, hour: 19)), ask("a1", "Grab dog food", start: at(day: 17, hour: 18))],
            now: now, calendar: calendar)
        XCTAssertEqual(entries.map { Inbox.title($0) }, ["Grab dog food", "Book a table", "Priya"])
        XCTAssertEqual(entries.map(\.group), [.today, .whenYouCan, .requests])
        XCTAssertEqual(Inbox.firstUp(entries, calendar: calendar)?.hasPrefix("First up: Grab dog food, "), true)
    }

    func testAnsweredThingsLeave() {
        var answered = ask("a1", "Grab dog food", start: nil)
        answered.state = .added
        let entries = Inbox.entries(requests: [], invites: [], asks: [answered], now: now, calendar: calendar)
        XCTAssertTrue(entries.isEmpty)
    }

    func testLaterKeepsItOffHomeButInTheInbox() {
        let entries = Inbox.entries(requests: [], invites: [],
                                    asks: [ask("a1", "One", start: nil), ask("a2", "Two", start: nil)],
                                    now: now, calendar: calendar)
        let top = Inbox.top(entries, later: ["ask-a1"])
        XCTAssertEqual(top.map(\.id), ["ask-a2"])
        XCTAssertEqual(entries.count, 2)
    }

    func testMarkAllReadOnlyClearsTheNumber() {
        let defaults = UserDefaults(suiteName: "InboxTests")!
        defaults.removePersistentDomain(forName: "InboxTests")
        let entries = Inbox.entries(requests: [Friends.Friend(id: "priya", name: "Priya")], invites: [],
                                    asks: [], now: now, calendar: calendar)
        XCTAssertEqual(Inbox.unread(entries, read: Inbox.readIds(defaults)), 1)
        Inbox.later("ask-gone", defaults)
        Inbox.markRead(entries, defaults)
        XCTAssertEqual(Inbox.unread(entries, read: Inbox.readIds(defaults)), 0)
        XCTAssertTrue(Inbox.laterIds(defaults).isEmpty, "Laters for things no longer waiting are forgotten")
        XCTAssertEqual(entries.count, 1, "Nothing is removed")
        defaults.removePersistentDomain(forName: "InboxTests")
    }

    func testMyOwnThingsNeverGoInTheInbox() {
        let defaults = UserDefaults(suiteName: "InboxTests.old")!
        defaults.removePersistentDomain(forName: "InboxTests.old")
        defaults.set(["item-1"], forKey: Inbox.oldSavedKey)
        Inbox.reset(defaults)
        XCTAssertNil(defaults.stringArray(forKey: Inbox.oldSavedKey), "What I'd put in the inbox before is cleared")
    }


    // MARK: - Undo

    func testHiddenLineComesBackForSomethingNew() {
        let defaults = UserDefaults(suiteName: "InboxTests.fold")!
        defaults.removePersistentDomain(forName: "InboxTests.fold")
        let old = Inbox.entries(requests: [], invites: [], asks: [ask("a1", "Grab dog food", start: nil)],
                                now: now, calendar: calendar)
        XCTAssertTrue(Inbox.foldShows(old, defaults))
        Inbox.hideFold(old, defaults)
        XCTAssertFalse(Inbox.foldShows(old, defaults), "Swiped away")
        let more = Inbox.entries(requests: [], invites: [],
                                 asks: [ask("a1", "Grab dog food", start: nil), ask("a2", "Call Mom", start: nil)],
                                 now: now, calendar: calendar)
        XCTAssertTrue(Inbox.foldShows(more, defaults), "Something new brings it back")
        Inbox.reset(defaults)
        XCTAssertTrue(Inbox.foldShows(old, defaults))
    }

    private func askEntry(_ title: String = "Grab dog food") -> InboxEntry {
        Inbox.entries(requests: [], invites: [], asks: [ask("a1", title, start: nil)], now: now, calendar: calendar)[0]
    }

    /// The inbox with a pretend send, so nothing reaches the server.
    @MainActor
    private func quietInbox(_ sent: @escaping (InboxEntry) -> Void) -> InboxState {
        let state = InboxState.shared
        Inbox.reset()
        state.reload()
        state.seconds = 0.05
        state.sendNo = { sent($0) }
        return state
    }

    @MainActor
    private func restore(_ state: InboxState) {
        Inbox.reset()
        state.reload()
        state.seconds = 3
        state.sendNo = { try await InboxActions.answer($0, yes: false) }
    }

    @MainActor
    func testUndoMeansTheNoIsNeverSent() async throws {
        var sent: [String] = []
        let state = quietInbox { sent.append($0.id) }
        defer { restore(state) }
        let entry = askEntry()

        state.sayNo([entry])
        XCTAssertEqual(state.undo?.text, "Said no to Grab dog food")
        XCTAssertTrue(state.pendingNo.contains(entry.id), "Hidden while the pill is up")
        state.undoLast()
        XCTAssertNil(state.undo)
        XCTAssertTrue(state.pendingNo.isEmpty)

        try await Task.sleep(for: .seconds(0.2))
        XCTAssertTrue(sent.isEmpty, "Undo: nobody is told")
    }

    @MainActor
    func testTheNoGoesThroughWhenThePillIsGone() async throws {
        var sent: [String] = []
        let state = quietInbox { sent.append($0.id) }
        defer { restore(state) }
        let entry = askEntry()

        state.sayNo([entry])
        XCTAssertTrue(sent.isEmpty, "Nothing happens yet")
        try await Task.sleep(for: .seconds(0.3))
        XCTAssertNil(state.undo)
        XCTAssertEqual(sent, [entry.id])
        XCTAssertTrue(state.pendingNo.isEmpty)
    }

    @MainActor
    func testUndoLaterPutsItBackOnTheFold() {
        let state = quietInbox { _ in }
        defer { restore(state) }
        let entry = askEntry()

        state.putOff(entry)
        XCTAssertTrue(state.later.contains(entry.id))
        XCTAssertEqual(state.undo?.text, "Grab dog food moved to the inbox")
        state.undoLast()
        XCTAssertFalse(state.later.contains(entry.id))
        XCTAssertFalse(Inbox.laterIds().contains(entry.id))
    }

    // MARK: - Challenges

    /// Angel hosts Gym; I'm "me". Sam joined, Priya hasn't answered.
    private func gym(me: String = "invited", state: String = "on") throws -> Challenge {
        let json = """
        {"id":"c1","host":"angel","title":"Gym","emoji":"🏋️","mode":"goal","weeks":6,"startsOn":"2027-01-04",
         "tz":"America/Chicago","weeklyStake":"","finalStake":"","teamWeeks":0,"photos":true,
         "state":"\(state)","endedAt":null,"week":null,"today":"2026-12-28",
         "people":[{"id":"angel","name":"Angel","status":"in","goal":3,"habit":null,"pausedWeek":null},
                   {"id":"me","name":"Cat","status":"\(me)","goal":3,"habit":null,"pausedWeek":null},
                   {"id":"sam","name":"Sam","status":"in","goal":2,"habit":null,"pausedWeek":null},
                   {"id":"priya","name":"Priya","status":"invited","goal":3,"habit":null,"pausedWeek":null}],
         "checks":[],"results":[],"keptPhotos":[],"canSeePhotos":"all","nudgesLeft":3}
        """
        return try JSONDecoder().decode(Challenge.self, from: Data(json.utf8))
    }

    func testAChallengeInviteWaitsInTheInboxAndOpensTheChallenge() throws {
        let entries = Inbox.entries(requests: [], invites: [], asks: [], challenges: [try gym()], now: now, calendar: calendar)
        XCTAssertEqual(entries.map(\.id), ["challenge-c1"])
        XCTAssertEqual(entries.first.map { Inbox.title($0) }, "🏋️ Gym")
        XCTAssertEqual(entries.first?.group, .whenYouCan)
        XCTAssertEqual(Inbox.unread(entries, read: []), 1, "It counts on the bell")
    }

    @MainActor
    func testAChallengeInviteSaysWhoAndWhatToTap() throws {
        let entry = Inbox.entries(requests: [], invites: [], asks: [], challenges: [try gym()], now: now, calendar: calendar)[0]
        XCTAssertEqual(InboxActions.yesTitle(entry), "See it")
        XCTAssertEqual(InboxActions.noTitle(entry), "No thanks")
        XCTAssertEqual(InboxActions.person(entry)?.id, "angel")
        XCTAssertTrue(InboxActions.subtitle(entry).hasPrefix("🏆 Angel challenged you · Starts "))
    }

    func testFriendsJoiningMyChallengeIsNewsThatOpensIt() throws {
        let news = Inbox.newsCandidates(shares: [], asksFromMe: [], challenges: [try gym(me: "in")], me: "me")
        // Sam said yes. Angel made it, and Priya hasn't answered: neither is news.
        XCTAssertEqual(news.map(\.sentence), ["🏆 Sam is in for Gym"])
        XCTAssertEqual(news.first?.challengeId, "c1")
        XCTAssertTrue(Inbox.newsCandidates(shares: [], asksFromMe: [], challenges: [try gym()], me: "me").isEmpty,
                      "Not in it yet: no news")
        XCTAssertTrue(Inbox.newsCandidates(shares: [], asksFromMe: [], challenges: [try gym(me: "in", state: "cancelled")],
                                           me: "me").isEmpty)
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
        let answers = [FriendAsk.State.added, .declined, .removed, .cancelled].map {
            FriendAsk(id: "b-\($0.rawValue)", person: "angel", name: "Angel", title: "Fix the fence", startsAt: nil,
                      precision: "none", state: $0)
        }
        XCTAssertEqual(Inbox.newsCandidates(shares: [], asksFromMe: answers).map(\.sentence), [
            "👍 Angel accepted Fix the fence", "🙅 Angel said no to Fix the fence",
            "🚫 Angel accepted, then dropped Fix the fence",
        ])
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
