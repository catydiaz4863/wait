import Foundation
import GRDB

/// One event or list I share with friends, or that a friend shared with me. It's one
/// thing, not a copy: whoever's going can change or cancel it, and everyone sees it.
/// The event itself is a normal Item (same id on every phone); this keeps who's on
/// it, my answer, and the nudges. See backend/src/shares.ts.
struct Share: Identifiable, Equatable, Codable {
    enum Kind: String, Codable { case event, list }

    struct Member: Codable, Equatable, Identifiable {
        var id: String
        var name: String?
        /// "going", "invited" or "declined".
        var status: String
        var me: Bool

        var displayName: String { name ?? "A friend" }
        var isGoing: Bool { status == "going" }
        var isInvited: Bool { status == "invited" }
        var hasDeclined: Bool { status == "declined" }
    }

    /// Scheduled nudges a friend set for me ("1 day before"): this phone sets them.
    struct NudgeForMe: Codable, Equatable {
        var from: String
        var fromName: String?
        var minutesBefore: [Int]
    }

    /// Nudges I've set for, or sent to, one person.
    struct MyNudge: Codable, Equatable {
        var to: String
        var sent: Int
        var minutesBefore: [Int]
    }

    var id: String
    var kind: Kind
    var createdBy: String
    /// "going", "invited" or "declined".
    var myStatus: String
    var members: [Member]
    var nudgesForMe: [NudgeForMe]
    var myNudges: [MyNudge]
    /// The event as last synced: shows the invite, and tells what changed.
    var event: SharedEvent?
    /// The list's name, for an invite to a list.
    var listName: String?
    /// A list only the person who shared it changes (48.11). The others look and claim.
    var viewOnly: Bool?

    var isGoing: Bool { myStatus == "going" }
    /// I shared it ("" until the first sync says who did).
    var isMine: Bool { createdBy == "" || members.first { $0.id == createdBy }?.me == true }
    /// Can see only, and it isn't mine: I can look and claim, nothing else.
    var looksOnly: Bool { viewOnly == true && !isMine }
    var isInvited: Bool { myStatus == "invited" }
    /// Everyone on it but me.
    var others: [Member] { members.filter { !$0.me } }
    var inviter: Member? { members.first { $0.id == createdBy && !$0.me } ?? others.first { $0.isGoing } }

    static let nudgesNow = 3

    func nudgesLeft(for friendId: String) -> Int {
        max(0, Self.nudgesNow - (myNudges.first { $0.to == friendId }?.sent ?? 0))
    }

    func scheduledNudges(for friendId: String) -> [Int] {
        myNudges.first { $0.to == friendId }?.minutesBefore ?? []
    }
}

extension Share: FetchableRecord, PersistableRecord {
    static let databaseTableName = "share"
}

/// What of an event is shared: what it is, when, where, and its note. Whether it's
/// done, its reminders, how important it is: those stay on each phone.
struct SharedEvent: Codable, Equatable {
    var id: String
    var title: String
    var kind: Item.Kind
    var timePrecision: TimePrecision
    var startAt: Date?
    var endAt: Date?
    var partOfDay: PartOfDay?
    var location: String?
    var place: Place?
    var note: String?
    var updatedAt: Date

    init(_ item: Item) {
        id = item.id
        title = item.title
        kind = item.kind
        timePrecision = item.timePrecision
        startAt = item.startAt
        endAt = item.endAt
        partOfDay = item.partOfDay
        location = item.location
        place = item.place
        note = item.note
        updatedAt = item.updatedAt
    }

    /// Puts the shared fields on my copy; the rest of it stays mine.
    func apply(to item: inout Item) {
        item.title = title
        item.kind = kind
        item.timePrecision = timePrecision
        item.startAt = startAt
        item.endAt = endAt
        item.partOfDay = partOfDay
        item.location = location
        item.place = place
        item.note = note
        item.updatedAt = updatedAt
    }

    /// A friend's event, new on this phone.
    var newItem: Item {
        var item = Item(id: id, title: title)
        apply(to: &item)
        item.importance = .must
        item.firmness = .locked
        item.createdAt = Date()
        return item
    }

    func sameTime(as other: SharedEvent) -> Bool {
        timePrecision == other.timePrecision && startAt == other.startAt && endAt == other.endAt
            && partOfDay == other.partOfDay
    }

    /// "Sat, Dec 13 · 5:00 PM", "Sat, Dec 13 · evening", "Sat, Dec 13".
    func whenText(calendar: Calendar = .current) -> String? {
        guard let startAt, timePrecision != .none else { return nil }
        var day = Date.FormatStyle.dateTime.weekday(.abbreviated).month(.abbreviated).day()
        day.calendar = calendar
        day.timeZone = calendar.timeZone
        let dayText = startAt.formatted(day)
        switch timePrecision {
        case .exact:
            // Follows the phone's 12/24-hour setting ("8:00 PM", not "20:00").
            let time = Date.FormatStyle(date: .omitted, time: .shortened, timeZone: calendar.timeZone)
            return "\(dayText) · \(startAt.formatted(time))"
        case .partOfDay:
            return "\(dayText) · \(partOfDay?.label.lowercased() ?? "")"
        case .range:
            guard let endAt else { return dayText }
            return "\(dayText) – \(endAt.formatted(day))"
        case .day, .none:
            return dayText
        }
    }

    /// Told to the others when the time changes: "Now Sat, Dec 13 · 6:00 PM (was 5:00 PM)".
    func change(from before: SharedEvent, calendar: Calendar = .current) -> String? {
        guard !sameTime(as: before), let now = whenText(calendar: calendar) else { return nil }
        guard let was = before.whenText(calendar: calendar) else { return "Now \(now)" }
        // Same day: just say the old time.
        let nowParts = now.components(separatedBy: " · ")
        let wasParts = was.components(separatedBy: " · ")
        let wasShort = nowParts.first == wasParts.first && wasParts.count == 2 ? wasParts[1] : was
        return "Now \(now) (was \(wasShort))"
    }
}

/// What of a list is shared: everything but where I shop for it.
struct SharedList: Codable, Equatable {
    var id: String
    var name: String
    var kind: ItemList.Kind
    var icon: String?
    /// Gone or keep when done, the same for everyone on it. Missing from older apps.
    var style: ItemList.Style?
    /// Add-ons, the same for everyone on it. Missing from older apps.
    var addOns: ListAddOns?
    /// What it's for, the same for everyone on it (50). Missing from older apps.
    var purpose: ItemList.Purpose?
    var purposeBy: String?
    var purposeAt: Date?
    var updatedAt: Date

    init(_ list: ItemList) {
        id = list.id
        name = list.name
        kind = list.kind
        icon = list.icon
        style = list.style
        addOns = list.addOns
        purpose = list.purpose
        purposeBy = list.purposeBy
        purposeAt = list.purposeAt
        updatedAt = list.updatedAt
    }

    /// Where I pin it stays mine.
    func apply(to list: inout ItemList) {
        list.name = name
        list.kind = kind
        list.icon = icon
        if let style { list.style = style }
        if let addOns { list.addOns = addOns }
        if let purpose {
            list.purpose = purpose
            list.purposeBy = purposeBy
            list.purposeAt = purposeAt
        }
        list.updatedAt = updatedAt
    }

    var newList: ItemList {
        var list = ItemList(id: id, name: name)
        apply(to: &list)
        return list
    }
}
