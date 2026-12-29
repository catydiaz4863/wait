import Foundation
import GRDB

/// Test mode: a second database on the phone for trying things out. My real
/// plans stay untouched in the real one, keep syncing to the backup when I'm
/// back, and keep their reminders. Test data never syncs and never schedules
/// notifications. Settings → Test mode.
enum TestMode {
    static let key = "testMode"

    static var isOn: Bool { UserDefaults.standard.bool(forKey: key) }
    /// Hides the TEST MODE tag, for screenshots and videos.
    static let hidesTagKey = "testModeHidesTag"
}

extension ItemStore {
    /// Switches to the test database or back to the real one.
    @MainActor
    func useTestMode(_ on: Bool) {
        guard on != isTesting else { return }
        UserDefaults.standard.set(on, forKey: TestMode.key)
        swapDatabase(on ? .testing : .shared, testing: on)
        ChatSession.shared.clear()  // the chat shouldn't remember the other mode's things
        // Friends: pretend ones in test mode, the real ones back after.
        Friends.shared.forget()
        Task { await Friends.shared.load() }
        onChange?(items)  // back to real: re-plans reminders and syncs what changed before
    }

    /// Test mode: deletes all the test data, for good.
    /// Real: deletes everything (plans, to-dos, lists, habits, memories) on this phone
    /// and, with the next sync, in the backup too. History events stay, unseen.
    @MainActor
    func eraseEverything() {
        if isTesting {
            do { try database.eraseEverything() } catch { print("wait.: failed to erase test data: \(error)") }
            DemoFriends.shared.reset()
            Task { await Friends.shared.load() }
            reload()
            onChange?(items)
        } else {
            let stamp = Date()
            write { db in
                try db.execute(
                    sql: """
                        UPDATE item SET deletedAt = ?, updatedAt = ?, nextCheckAt = NULL, needsSync = 1
                        WHERE deletedAt IS NULL
                        """,
                    arguments: [stamp, stamp])
                for table in ["itemList", "listEntry", "memory", "habit", "habitCheck", "schedule", "friendCircle", "thingLink"] {
                    try db.execute(
                        sql: "UPDATE \(table) SET deletedAt = ?, updatedAt = ?, needsSync = 1 WHERE deletedAt IS NULL",
                        arguments: [stamp, stamp])
                }
            }
        }
        for key in ["dismissedInsights", Self.celebratedHabitsKey] {
            UserDefaults.standard.removeObject(forKey: key)
        }
        ChatSession.shared.clear()
    }

    /// Signing out: clears this phone's copy (and the test data) without touching the
    /// backup. Nothing is marked to sync, and the sync starts over from the beginning.
    @MainActor
    func forgetLocalData() {
        for database in [AppDatabase.shared, AppDatabase.testing] {
            do { try database.eraseEverything() } catch { print("wait.: failed to clear this phone: \(error)") }
        }
        reload()
        onChange?(items)
        for key in ["dismissedInsights", Self.celebratedHabitsKey] {
            UserDefaults.standard.removeObject(forKey: key)
        }
        ChatSession.shared.clear()
    }
}
