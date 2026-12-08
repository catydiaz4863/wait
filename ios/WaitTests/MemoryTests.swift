import XCTest
@testable import Wait

/// What wait. knows about me: learning from the chat, undo, sync, and my day's hours.
final class MemoryTests: XCTestCase {
    private var store: ItemStore!
    private let now = TestClock.now
    private let calendar = TestClock.calendar

    override func setUpWithError() throws {
        store = ItemStore(database: try AppDatabase.empty(), calendar: calendar)
    }

    func testContextRefsNewestFirst() {
        // Built from fixed times: two saves in a row can land in the same millisecond.
        let work = Memory(text: "Works 9-5 on weekdays", category: .routine,
                          createdAt: TestClock.day(1), updatedAt: TestClock.day(1))
        let sister = Memory(text: "Maya is their sister", category: .people,
                            createdAt: TestClock.day(2), updatedAt: TestClock.day(3))

        let context = MemoryContext.build([work, sister])
        XCTAssertEqual(context.wire.map(\.text), ["Maya is their sister", "Works 9-5 on weekdays"])
        XCTAssertEqual(context.wire.first?.ref, "m1")
        XCTAssertEqual(context.memories["m2"]?.category, .routine)
    }

    func testRememberForgetApplyAndUndo() {
        let old = store.remember("Maya is their sister", category: .people)!
        let context = MemoryContext.build(store.memories)
        let plan = CaptureService.Plan(
            actions: [], summary: "", question: "",
            remember: [RememberWire(text: "Maya is their cousin", category: "people"),
                       RememberWire(text: "  "),
                       RememberWire(text: "maya is their cousin")],  // same thing twice
            forget: ["m1", "m9"])

        let result = CaptureMapper.result(of: plan, context: [:], memories: context, now: now, calendar: calendar)
        XCTAssertEqual(result.remembered.map(\.text), ["Maya is their cousin"])
        XCTAssertEqual(result.remembered.first?.source, .chat)
        XCTAssertEqual(result.forgotten.map(\.id), [old.id])
        XCTAssertFalse(result.isEmpty)

        store.applyCapture(result)
        XCTAssertEqual(store.memories.map(\.text), ["Maya is their cousin"])

        store.undoCapture(result)
        XCTAssertEqual(store.memories.map(\.text), ["Maya is their sister"])
    }

    func testLearningOffStillForgets() {
        store.remember("Works 9-5 on weekdays", category: .routine)
        let changes = CaptureMapper.memoryChanges(
            remember: [RememberWire(text: "Loves ramen", category: "likes")], forget: ["m1"],
            context: MemoryContext.build(store.memories), learns: false, now: now)
        XCTAssertTrue(changes.remembered.isEmpty)
        XCTAssertEqual(changes.forgotten.count, 1)
    }

    func testMemoriesSyncAsRecords() throws {
        let memory = store.remember("Hates morning plans", category: .likes)!
        let pending = store.pendingChanges()
        XCTAssertEqual(pending.memories.map(\.id), [memory.id])

        let json = try JSONSerialization.jsonObject(
            with: SyncWire.makeEncoder().encode(SyncWire.request(since: 0, pending: pending))) as? [String: Any]
        let records = json?["records"] as? [[String: Any]]
        XCTAssertEqual(records?.first?["kind"] as? String, "memory")
        XCTAssertEqual((records?.first?["data"] as? [String: Any])?["text"] as? String, "Hates morning plans")

        store.markSynced(pending)
        XCTAssertTrue(store.pendingChanges().memories.isEmpty)

        var remote = memory
        remote.text = "Hates plans before 10"
        remote.updatedAt = memory.updatedAt.addingTimeInterval(60)
        XCTAssertTrue(store.applyRemote(items: [], events: [], memories: [remote]))
        XCTAssertEqual(store.memories.first?.text, "Hates plans before 10")
    }

    // MARK: - My day's hours

    private func done(at hour: Int, _ minute: Int = 0, daysAgo: Int) -> Item {
        var item = Item(title: "Thing")
        item.status = .done
        item.completedAt = TestClock.date(2026, 12, 9 - daysAgo, hour, minute)
        return item
    }

    func testLearnsALateRhythm() {
        // Mostly between noon and midnight, one 1 AM.
        var items = (1...12).map { done(at: 12 + ($0 % 11), daysAgo: $0) }
        items.append(done(at: 1, daysAgo: 2))
        let learned = Rhythm.learned(from: items, now: now, calendar: calendar)
        XCTAssertEqual(learned?.count, 13)
        // Usual earliest 1 PM → 12:30, but the day never starts after noon; usual latest 10 PM → 10:30 PM.
        XCTAssertEqual(learned?.window, Slotting.Window(start: 12 * 60, end: 22 * 60 + 30))
    }

    func testTooLittleHistoryUsesStandardHours() {
        let defaults = UserDefaults(suiteName: "MemoryTests.\(UUID())")!
        let few = (1...3).map { done(at: 20, daysAgo: $0) }
        let hours = Rhythm.hours(items: few, now: now, calendar: calendar, defaults: defaults)
        XCTAssertEqual(hours.window, Slotting.day)
        XCTAssertEqual(hours.source, .standard)

        Rhythm.save(Slotting.Window(start: 10 * 60, end: 23 * 60), defaults)
        XCTAssertEqual(Rhythm.hours(items: few, now: now, calendar: calendar, defaults: defaults).source, .mine)
    }

    func testSlottingUsesMyHours() {
        var laundry = Item(title: "Laundry")
        laundry.timePrecision = .day
        laundry.startAt = TestClock.day(12)
        let picked = Slotting.scheduled(
            laundry, minutes: 60, among: [], hours: Slotting.Window(start: 13 * 60, end: 23 * 60),
            now: now, calendar: calendar)
        XCTAssertEqual(picked?.startAt, TestClock.date(2026, 12, 12, 13))
    }

    func testClockLabel() {
        XCTAssertEqual(Rhythm.label(Slotting.Window(start: 9 * 60, end: 21 * 60 + 30)), "9 AM – 9:30 PM")
        XCTAssertEqual(Rhythm.clock(0), "12 AM")
        XCTAssertEqual(Rhythm.clock(12 * 60), "12 PM")
    }
}
