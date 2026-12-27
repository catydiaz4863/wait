import UIKit

/// Pretend friends for test mode, so the sample week shows Friends fully (for trying it
/// out, App Review, screenshots and videos). Everything here stays on this phone: in test
/// mode Friends sends nothing to the server and asks this instead, which answers like
/// the backend would. Made-up people: Maya, Diego and Leo are friends, Priya asked to be
/// one, and Jordan hasn't answered yet.
@MainActor
final class DemoFriends {
    static let shared = DemoFriends()

    private struct Person {
        var id: String
        var name: String
        var emoji: String
        var color: UIColor
        var straightOn = false
        var letsMeAdd = false
        /// What they let me see, and what I let them see (section 40).
        var theirLevel: FreeTime.Level = .busy
        var myLevel: FreeTime.Level = .busy
        var myAlways: FreeTime.Level = .busy
        var myUntil: Date?
        var vibe: String?
        var vibeLabel: String?
        var hasPicture = true
    }

    static let maya = "demo-maya"
    static let sam = "demo-sam"
    static let leo = "demo-leo"
    static let priya = "demo-priya"
    static let jordan = "demo-jordan"

    private var myName = "Cat"
    private var friends: [Person] = []
    private var requests: [Person] = []
    private var sent: [Person] = []
    private var blocked: [Person] = []
    private var asksToMe: [FriendAsk] = []
    private var asksFromMe: [FriendAsk] = []
    private var freeOff = false
    private var freeAsks: [[String: String]] = []

    private init() { reset() }

    /// Back to the starting cast (Add sample stuff, Erase test data).
    func reset(now: Date = Date(), calendar: Calendar = .current) {
        let month = now.formatted(.dateTime.month(.wide))
        friends = [
            Person(id: Self.maya, name: "Maya", emoji: "🌻", color: UIColor(red: 1.0, green: 0.86, blue: 0.55, alpha: 1),
                   theirLevel: .work, vibe: "social", vibeLabel: month),
            Person(id: Self.sam, name: "Diego", emoji: "🎧", color: UIColor(red: 0.62, green: 0.80, blue: 1.0, alpha: 1),
                   straightOn: true, letsMeAdd: true, theirLevel: .all, vibe: "home", vibeLabel: month),
            Person(id: Self.leo, name: "Leo", emoji: "🌵", color: UIColor(red: 0.70, green: 0.90, blue: 0.70, alpha: 1),
                   theirLevel: .none, vibe: "hustler", vibeLabel: month, hasPicture: false),
        ]
        requests = [Person(id: Self.priya, name: "Priya", emoji: "🌙", color: UIColor(red: 0.85, green: 0.75, blue: 1.0, alpha: 1))]
        sent = [Person(id: Self.jordan, name: "Jordan", emoji: "⚡️", color: .systemOrange, hasPicture: false)]
        blocked = []
        freeOff = false
        // Maya asked to see my work schedule (answer it from the inbox or the notification).
        freeAsks = [["id": Self.maya, "level": "work"]]
        let evening = calendar.date(bySettingHour: 18, minute: 0, second: 0, of: now) ?? now
        asksToMe = [
            FriendAsk(id: "demo-ask-dogfood", person: Self.sam, name: "Diego", title: "Grab dog food on the way home",
                      startsAt: FriendAsk.wireDate(evening), precision: "day", state: .asked),
        ]
        asksFromMe = [
            FriendAsk(id: "demo-ask-tickets", person: Self.maya, name: "Maya", title: "Get the concert tickets",
                      startsAt: nil, precision: "none", state: .asked),
            FriendAsk(id: "demo-ask-reservation", person: Self.sam, name: "Diego", title: "Book a table for Saturday",
                      startsAt: nil, precision: "none", state: .added),
            FriendAsk(id: "demo-ask-jobinfo", person: Self.leo, name: "Leo", title: "Send the job info",
                      startsAt: nil, precision: "none", state: .added, nudges: 3),
        ]
    }

    /// Answers like the backend at `path` would.
    func respond(_ path: String, method: String, body: Data?, now: Date = Date(), calendar: Calendar = .current) -> (Data, Int) {
        let input = body.flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any] ?? [:]
        let id = input["id"] as? String
        switch path {
        case "v1/friends" where method == "GET":
            return json([
                "me": ["name": myName, "code": "CAT-7Q4", "pictureRev": 0, "freeOff": freeOff],
                "friends": friends.map(wire), "requests": requests.map(wire), "freeAsks": freeAsks,
                "sent": sent.map(wire), "blocked": blocked.map { ["id": $0.id, "name": $0.name] },
            ])
        case "v1/friends/name":
            myName = (input["name"] as? String) ?? myName
        case "v1/friends/add":
            let person = Person(id: "demo-\(UUID().uuidString.prefix(6))", name: "Alex", emoji: "🍀",
                                color: .systemTeal, hasPicture: false)
            sent.append(person)
            return json(["requested": wire(person)])
        case "v1/friends/accept":
            guard let index = requests.firstIndex(where: { $0.id == id }) else { return status(404) }
            var person = requests.remove(at: index)
            person.myLevel = freeOff ? .none : .busy
            person.myAlways = person.myLevel
            friends.append(person)
            return json(["friend": wire(person)])
        case "v1/friends/decline":
            requests.removeAll { $0.id == id }
        case "v1/friends/remove":
            friends.removeAll { $0.id == id }
            sent.removeAll { $0.id == id }
        case "v1/friends/block":
            if let person = (friends + requests + sent).first(where: { $0.id == id }) { blocked.append(person) }
            friends.removeAll { $0.id == id }
            requests.removeAll { $0.id == id }
            sent.removeAll { $0.id == id }
            asksToMe.removeAll { $0.person == id }
            asksFromMe.removeAll { $0.person == id }
        case "v1/friends/unblock":
            blocked.removeAll { $0.id == id }
        case "v1/friends/trust":
            update(id) { $0.straightOn = input["straightOn"] as? Bool ?? false }
        case "v1/free/share":
            let level = (input["level"] as? String).flatMap(FreeTime.Level.init(rawValue:))
                ?? ((input["on"] as? Bool ?? false) ? .busy : .none)
            update(id) { $0.myLevel = level; $0.myAlways = level; $0.myUntil = nil }
            if level != .none { freeOff = false }
        case "v1/free/off":
            freeOff = input["off"] as? Bool ?? false
            for index in friends.indices {
                if freeOff { friends[index].myLevel = .none; friends[index].myAlways = .none; friends[index].myUntil = nil }
                else if friends[index].myLevel == .none { friends[index].myLevel = .busy; friends[index].myAlways = .busy }
            }
        case "v1/free/ask":
            return json(["ok": true])  // pretend friends never answer
        case "v1/free/answer":
            guard let ask = freeAsks.first(where: { $0["id"] == id }) else { return status(404) }
            freeAsks.removeAll { $0["id"] == id }
            let level = ask["level"].flatMap(FreeTime.Level.init(rawValue:)) ?? .busy
            switch input["answer"] as? String {
            case "always": update(id) { $0.myLevel = max($0.myLevel, level); $0.myAlways = $0.myLevel; $0.myUntil = nil }
            case "hour": update(id) { $0.myLevel = max($0.myLevel, level); $0.myUntil = now.addingTimeInterval(3600) }
            default: break
            }
        case "v1/free/of":
            guard let person = friends.first(where: { $0.id == id }), person.theirLevel != .none else {
                return json(["shared": false, "level": "none", "blocks": []])
            }
            let blocks = FreeTime.wire(busy(of: person.id, now: now, calendar: calendar), level: person.theirLevel)
            return json(["shared": true, "level": person.theirLevel.rawValue, "blocks": blocks.map(\.json)])
        case "v1/picture/of":
            guard let person = (friends + requests + sent).first(where: { $0.id == id }), person.hasPicture,
                  let data = Self.avatar(person.emoji, person.color) else { return json(["data": NSNull()]) }
            return json(["data": data.base64EncodedString()])
        case "v1/picture":
            return json(["rev": 1])
        case "v1/asks" where method == "GET":
            return json(["toMe": asksToMe.map(wire), "fromMe": asksFromMe.map(wire)])
        case "v1/asks":
            guard let to = input["to"] as? String, let person = friends.first(where: { $0.id == to }) else { return status(403) }
            let state: FriendAsk.State = person.letsMeAdd ? .added : .asked
            asksFromMe.append(FriendAsk(
                id: input["id"] as? String ?? UUID().uuidString, person: to, name: person.name,
                title: input["title"] as? String ?? "", startsAt: input["startsAt"] as? String,
                precision: input["precision"] as? String ?? "none", state: state))
            return json(["state": state.rawValue])
        case "v1/asks/answer":
            if let index = asksToMe.firstIndex(where: { $0.id == id }) {
                switch input["answer"] as? String {
                case "add": asksToMe[index].state = .added
                case "done": asksToMe[index].state = .done
                case "removed": asksToMe[index].state = .removed
                default: asksToMe.remove(at: index)
                }
            }
        case "v1/asks/nudge":
            guard let index = asksFromMe.firstIndex(where: { $0.id == id }) else { return status(404) }
            guard asksFromMe[index].isOpen else { return status(409) }
            guard asksFromMe[index].nudgesLeft > 0 else { return status(429) }
            asksFromMe[index].nudges = (asksFromMe[index].nudges ?? 0) + 1
            return json(["nudges": asksFromMe[index].nudges ?? 1])
        case "v1/asks/drop":
            guard let index = asksFromMe.firstIndex(where: { $0.id == id }) else { return status(404) }
            asksFromMe[index].state = .cancelled
            return json(["state": "cancelled"])
        case "v1/shares/nudge":
            return json(["left": 2])
        default:
            break  // shares, nudges, free blocks, vibe, push, cards: just "ok"
        }
        return json(["ok": true])
    }

    // MARK: - Helpers

    private func update(_ id: String?, _ change: (inout Person) -> Void) {
        guard let index = friends.firstIndex(where: { $0.id == id }) else { return }
        change(&friends[index])
    }

    private func wire(_ person: Person) -> [String: Any] {
        var out: [String: Any] = [
            "id": person.id, "name": person.name, "pictureRev": person.hasPicture ? 1 : 0,
            "straightOn": person.straightOn, "letsMeAdd": person.letsMeAdd,
            "sharesFree": person.theirLevel != .none, "iShareFree": person.myLevel != .none,
            "freeLevel": person.theirLevel.rawValue, "myFreeLevel": person.myLevel.rawValue,
            "myFreeAlways": person.myAlways.rawValue,
        ]
        if let until = person.myUntil { out["myFreeUntil"] = SyncWire.string(from: until) }
        if let vibe = person.vibe { out["vibe"] = vibe }
        if let label = person.vibeLabel { out["vibeLabel"] = label }
        return out
    }

    private func wire(_ ask: FriendAsk) -> [String: Any] {
        var out: [String: Any] = [
            "id": ask.id, "person": ask.person, "name": ask.name, "title": ask.title,
            "precision": ask.precision, "state": ask.state.rawValue, "nudges": ask.nudges ?? 0,
        ]
        if let created = ask.createdAt { out["createdAt"] = created }
        if let start = ask.startsAt { out["startsAt"] = start }
        return out
    }

    /// A believable week: Maya works days, Diego has a job and evening plans, both free this weekend.
    private func busy(of id: String, now: Date, calendar: Calendar) -> [FreeTime.Block] {
        let today = calendar.startOfDay(for: now)
        var blocks: [FreeTime.Block] = []
        for offset in 0..<7 {
            guard let day = calendar.date(byAdding: .day, value: offset, to: today) else { continue }
            let weekday = calendar.component(.weekday, from: day)
            let weekend = weekday == 1 || weekday == 7
            func block(_ from: Int, _ to: Int, _ kind: FreeTime.Kind = .busy, _ title: String? = nil) {
                guard let start = calendar.date(bySettingHour: from, minute: 0, second: 0, of: day),
                      let end = calendar.date(bySettingHour: to, minute: 0, second: 0, of: day) else { return }
                blocks.append(FreeTime.Block(start: start, end: end, kind: kind, title: title))
            }
            if id == Self.maya {
                if !weekend { block(9, 17, .work) } else { block(11, 13, .plan, "Brunch") }
            } else if !weekend {
                block(8, 16, .work)
                if offset % 2 == 1 { block(19, 21, .plan, "Climbing") }
            }
        }
        return blocks
    }

    private func json(_ value: Any) -> (Data, Int) {
        ((try? JSONSerialization.data(withJSONObject: value)) ?? Data("{}".utf8), 200)
    }

    private func status(_ code: Int) -> (Data, Int) { (Data("{}".utf8), code) }

    /// A round, colorful picture with an emoji: stands in for a photo.
    static func avatar(_ emoji: String, _ color: UIColor) -> Data? {
        let side = Pictures.side
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let image = UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).image { context in
            color.setFill()
            context.fill(CGRect(x: 0, y: 0, width: side, height: side))
            let text = emoji as NSString
            let attributes: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: side * 0.55)]
            let size = text.size(withAttributes: attributes)
            text.draw(at: CGPoint(x: (side - size.width) / 2, y: (side - size.height) / 2), withAttributes: attributes)
        }
        return image.jpegData(compressionQuality: 0.8)
    }
}
