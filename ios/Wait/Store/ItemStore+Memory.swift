import Foundation
import GRDB

/// What wait. knows about me. Saved, synced and deleted like lists.
extension ItemStore {
    /// "Learn from what I tell you" in Settings. Off: the chat still uses what it
    /// knows, but doesn't save anything new.
    static var learnsFromChats: Bool {
        get { UserDefaults.standard.object(forKey: "learnFromChats") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "learnFromChats") }
    }

    @discardableResult
    func remember(_ text: String, category: Memory.Category = .other, source: Memory.Source = .me) -> Memory? {
        guard let trimmed = Self.nonEmpty(text) else { return nil }
        let memory = Memory(text: trimmed, category: category, source: source)
        write { db in try memory.insert(db) }
        return memory
    }

    func update(_ memory: Memory) {
        guard let text = Self.nonEmpty(memory.text) else { return forget(memory) }
        var changed = memory
        changed.text = text
        changed.updatedAt = Date()
        write { db in try Self.saveRecord(changed, db) }
    }

    func forget(_ memory: Memory) {
        var gone = memory
        gone.deletedAt = Date()
        gone.updatedAt = Date()
        write { db in try Self.saveRecord(gone, db) }
    }

    /// "Forget everything" in Settings.
    func forgetAll() {
        let stamp = Date()
        let all = memories
        guard !all.isEmpty else { return }
        write { db in
            for memory in all {
                var gone = memory
                gone.deletedAt = stamp
                gone.updatedAt = stamp
                try Self.saveRecord(gone, db)
            }
        }
    }
}
