import Foundation
import Observation

/// M1 spike: a throwaway test item. The real Item model arrives in M2.
struct SpikeItem: Identifiable, Codable, Equatable {
    enum Status: String, Codable {
        case open, done, dropped
    }

    let id: UUID
    var title: String
    var status: Status = .open
    var note: String?
    var nextCheckAt: Date?

    static let sampleTitles = [
        "Call landlord about the house",
        "Buy clothes",
        "Pay Hannah back $40",
        "Gym today?",
    ]
}

/// One handled notification action, the evidence the spike collects.
struct LogEntry: Identifiable, Codable {
    let id: UUID
    let date: Date
    let itemTitle: String
    let action: String
    let appState: String
    let secondsSinceLaunch: Double

    /// The app was launched in the background just to handle this action,
    /// meaning it was fully closed when the button was tapped.
    var looksLikeColdLaunch: Bool {
        appState == "background" && secondsSinceLaunch < 5
    }
}

/// Persists spike data as JSON in Application Support. Uses the default file
/// protection (readable after first unlock), so writes work from the lock screen.
@Observable
final class SpikeStore {
    static let shared = SpikeStore()

    /// What "Tomorrow" means during the spike, so it can be tested quickly.
    static let tomorrowDelay: TimeInterval = 60

    private(set) var items: [SpikeItem] = []
    private(set) var log: [LogEntry] = []

    private struct Snapshot: Codable {
        var items: [SpikeItem]
        var log: [LogEntry]
    }

    private let fileURL: URL

    private init() {
        let directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        fileURL = directory.appendingPathComponent("spike.json")
        reload()
        if items.isEmpty {
            items = Self.freshSamples()
            save()
        }
    }

    // MARK: - Persistence

    func reload() {
        guard
            let data = try? Data(contentsOf: fileURL),
            let snapshot = try? JSONDecoder().decode(Snapshot.self, from: data)
        else { return }
        items = snapshot.items
        log = snapshot.log
    }

    private func save() {
        do {
            let data = try JSONEncoder().encode(Snapshot(items: items, log: log))
            try data.write(to: fileURL, options: .atomic)
        } catch {
            print("wait.: failed to save spike data: \(error)")
        }
    }

    // MARK: - Actions

    /// Applies a notification action. Returns the updated item, if found.
    @discardableResult
    func handle(
        actionID: String,
        itemID: UUID,
        note: String?,
        appState: String,
        secondsSinceLaunch: Double
    ) -> SpikeItem? {
        reload()  // Another launch may have written since we last read.
        guard let index = items.firstIndex(where: { $0.id == itemID }) else { return nil }

        switch actionID {
        case CheckInAction.done.rawValue:
            items[index].status = .done
            items[index].nextCheckAt = nil
        case CheckInAction.tomorrow.rawValue:
            items[index].status = .open
            items[index].nextCheckAt = Date().addingTimeInterval(Self.tomorrowDelay)
        case CheckInAction.drop.rawValue:
            items[index].status = .dropped
            items[index].nextCheckAt = nil
        case CheckInAction.note.rawValue:
            items[index].note = note
        default:
            break
        }

        log.append(LogEntry(
            id: UUID(),
            date: Date(),
            itemTitle: items[index].title,
            action: CheckInAction.label(for: actionID),
            appState: appState,
            secondsSinceLaunch: secondsSinceLaunch))

        save()
        return items[index]
    }

    func addSample() {
        let title = SpikeItem.sampleTitles[items.count % SpikeItem.sampleTitles.count]
        items.append(SpikeItem(id: UUID(), title: title))
        save()
    }

    func reopen(_ item: SpikeItem) {
        guard let index = items.firstIndex(where: { $0.id == item.id }) else { return }
        items[index].status = .open
        items[index].note = nil
        items[index].nextCheckAt = nil
        save()
    }

    func reset() {
        items = Self.freshSamples()
        log = []
        save()
    }

    private static func freshSamples() -> [SpikeItem] {
        SpikeItem.sampleTitles.map { SpikeItem(id: UUID(), title: $0) }
    }
}
