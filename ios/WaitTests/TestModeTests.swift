import XCTest
@testable import Wait

/// Test mode's erase and sample data (on in-memory databases, never the real ones).
@MainActor
final class TestModeTests: XCTestCase {
    private func store(testing: Bool) throws -> ItemStore {
        let store = ItemStore(database: try AppDatabase.empty())
        if testing { store.swapDatabase(try AppDatabase.empty(), testing: true) }
        return store
    }

    func testSampleStuffOnlyGoesIntoTestMode() throws {
        let real = try store(testing: false)
        TestData.fill(real)
        XCTAssertTrue(real.items.isEmpty)

        let test = try store(testing: true)
        TestData.fill(test)
        XCTAssertEqual(test.items.filter { $0.sessionFor == nil }.count, 50)
        // An exam: on the calendar, with study sessions booked before it.
        let study = try XCTUnwrap(test.items.first { $0.title == "Bio: Study for Exam 2" })
        XCTAssertGreaterThan(Deadlines.progress(of: study, among: test.items).total, 0)
        XCTAssertNotNil(test.items.first { $0.title == "Bio: Exam 2" && $0.firmness == .locked })
        // Bio's two late quizzes: Home offers to give it more time.
        XCTAssertTrue(test.insights().contains { $0.title == "Bio tends to run long" })
        // School and work: a deadline with one session done and more booked ahead.
        let quiz = try XCTUnwrap(test.items.first { $0.title == "Bio: Ch. 12 quiz" })
        XCTAssertEqual(quiz.area, .school)
        XCTAssertEqual(Deadlines.progress(of: quiz, among: test.items).done, 1)
        XCTAssertGreaterThan(Deadlines.progress(of: quiz, among: test.items).total, 1)
        XCTAssertTrue(AreaFilter.offered(test.items))
        // Morning plans that offer a wake-up (tomorrow's 9 AM Biology, the 7 AM lab).
        XCTAssertTrue(test.items.contains { WakeUps.isCandidate($0, calendar: .current) })
        XCTAssertEqual(test.habits.map(\.name), ["Gym", "Water the plants", "Read"])
        XCTAssertEqual(Set(test.lists.map(\.name)),
                       ["Groceries", "Restaurants to try", "Packing for Miami", "Gift ideas", "Movies to watch"])
        XCTAssertEqual(test.memories.count, 9)
        // Places for suggestions: each has a kind; two loved, one only been.
        let places = test.entries.filter { $0.place != nil }
        XCTAssertEqual(places.count, 8)
        XCTAssertTrue(places.allSatisfy { !($0.place?.category ?? "").isEmpty })
        XCTAssertEqual(Set(places.filter { $0.lovedAt != nil }.map(\.text)), ["Marlowe's", "Blue Harbor"])
        XCTAssertEqual(places.filter { $0.isDone && $0.lovedAt == nil }.map(\.text), ["Taquería La Palma"])
        let landlord = try XCTUnwrap(test.items.first { $0.title == "Call landlord" })
        XCTAssertEqual(test.moveCounts()[landlord.id], 2)  // the next move asks
        let gym = try XCTUnwrap(test.habits.first { $0.name == "Gym" })
        XCTAssertEqual(test.progress(gym).allTime, 15)
        // Weekend work hours, and things shared with the pretend friends.
        XCTAssertEqual(test.schedules.map(\.name), ["Bookstore"])
        XCTAssertEqual(test.invites.map { $0.event?.title }, ["🧠 Trivia night"])
        let brunch = try XCTUnwrap(test.items.first { $0.title == "Brunch with Maya" && $0.status == .open })
        XCTAssertTrue(test.isShared(brunch.id))
        let groceries = try XCTUnwrap(test.lists.first { $0.name == "Groceries" })
        XCTAssertTrue(test.isShared(groceries.id))
    }

    /// The pretend friends answer like the backend, and keep what changes.
    func testDemoFriendsAnswerLikeTheBackend() throws {
        let demo = DemoFriends.shared
        demo.reset()
        struct List: Decodable { let friends: [Friends.Friend]; let requests: [Friends.Friend] }
        func list() throws -> List {
            let (data, code) = demo.respond("v1/friends", method: "GET", body: nil)
            XCTAssertEqual(code, 200)
            return try JSONDecoder().decode(List.self, from: data)
        }
        XCTAssertEqual(try list().friends.map(\.displayName), ["Maya", "Diego", "Leo"])
        XCTAssertEqual(try list().friends.first?.vibe, "social")
        XCTAssertEqual(demo.respond("v1/friends/accept", method: "POST", body: Data(#"{"id":"demo-priya"}"#.utf8)).1, 200)
        XCTAssertEqual(try list().friends.count, 4)
        XCTAssertTrue(try list().requests.isEmpty)

        // Diego lets me add things straight on; Maya gets an ask.
        struct State: Decodable { let state: FriendAsk.State }
        let toSam = demo.respond("v1/asks", method: "POST", body: Data(#"{"id":"a1","to":"demo-sam","title":"Buy milk"}"#.utf8))
        XCTAssertEqual(try JSONDecoder().decode(State.self, from: toSam.0).state, .added)
        let toMaya = demo.respond("v1/asks", method: "POST", body: Data(#"{"id":"a2","to":"demo-maya","title":"Call me"}"#.utf8))
        XCTAssertEqual(try JSONDecoder().decode(State.self, from: toMaya.0).state, .asked)

        // A picture for Maya, none for Leo; free time only for those who share it.
        struct Picture: Decodable { let data: String? }
        let maya = demo.respond("v1/picture/of", method: "POST", body: Data(#"{"id":"demo-maya"}"#.utf8))
        XCTAssertNotNil(try JSONDecoder().decode(Picture.self, from: maya.0).data)
        let leo = demo.respond("v1/picture/of", method: "POST", body: Data(#"{"id":"demo-leo"}"#.utf8))
        XCTAssertNil(try JSONDecoder().decode(Picture.self, from: leo.0).data)
        struct Free: Decodable { let shared: Bool; let blocks: [[Int]] }
        let free = demo.respond("v1/free/of", method: "POST", body: Data(#"{"id":"demo-maya"}"#.utf8))
        XCTAssertFalse(try JSONDecoder().decode(Free.self, from: free.0).blocks.isEmpty)
        let none = demo.respond("v1/free/of", method: "POST", body: Data(#"{"id":"demo-leo"}"#.utf8))
        XCTAssertFalse(try JSONDecoder().decode(Free.self, from: none.0).shared)
        demo.reset()
    }

    func testErasingTestDataDeletesItForGood() throws {
        let test = try store(testing: true)
        TestData.fill(test)
        test.eraseEverything()
        XCTAssertTrue(test.items.isEmpty)
        XCTAssertTrue(test.habits.isEmpty && test.lists.isEmpty && test.memories.isEmpty)
        XCTAssertFalse(test.hasPendingChanges)  // gone, not waiting to sync
    }

    func testStartingFreshAlsoClearsTheBackup() throws {
        let real = try store(testing: false)
        real.add(Item(title: "Old test thing"))
        let gym = try XCTUnwrap(real.addHabit(name: "Gym", emoji: "🏋️", perWeek: 3))
        real.toggleCheck(gym, on: Date())
        _ = real.createList(name: "Groceries")
        _ = real.remember("Maya is their sister")
        real.markSynced(real.pendingChanges())

        real.eraseEverything()
        XCTAssertTrue(real.items.isEmpty && real.habits.isEmpty && real.habitChecks.isEmpty)
        XCTAssertTrue(real.lists.isEmpty && real.memories.isEmpty)
        // The deletions go up with the next sync, so the backup doesn't bring them back.
        let pending = real.pendingChanges()
        XCTAssertEqual(pending.items.count, 1)
        XCTAssertNotNil(pending.items.first?.deletedAt)
        XCTAssertEqual(pending.habits.count + pending.habitChecks.count + pending.lists.count + pending.memories.count, 4)
    }
}
