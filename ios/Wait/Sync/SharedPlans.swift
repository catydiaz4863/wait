import Foundation
import Observation

/// Shared plans: "Posada 🎄". The host asks a few questions, everyone votes in rounds
/// (or all at once), then everyone RSVPs. The server decides when rounds end and sends
/// the notifications (backend/src/plans.ts). Mocks: section 34.
///
/// Needs an account: in test mode there's no shared plans (pretend friends can't vote).
@MainActor
@Observable
final class SharedPlans {
    static let shared = SharedPlans(sync: .shared, store: .shared)

    private(set) var plans: [SharedPlan] = []
    private(set) var isLoading = false

    private let sync: SyncService
    private let store: ItemStore
    private let session: URLSession

    init(sync: SyncService, store: ItemStore, session: URLSession = .shared) {
        self.sync = sync
        self.store = store
        self.session = session
    }

    var isAvailable: Bool { !store.isTesting && sync.config != nil && sync.isBuiltIn }

    func plan(_ id: String) -> SharedPlan? { plans.first { $0.id == id } }

    /// Hosting, then the ones I'm on; cancelled ones aren't shown.
    var hosting: [SharedPlan] { plans.filter { $0.isHost && $0.state != .cancelled } }
    var joined: [SharedPlan] { plans.filter { !$0.isHost && $0.state != .cancelled } }
    /// Polls waiting on my vote (34.25).
    var needMyVote: [SharedPlan] { plans.filter { $0.state == .voting && !$0.iVotedOnOpen } }

    enum PlanError: LocalizedError {
        case unavailable, tooMany, tooLate, notFound, noNudgesLeft, server(Int)

        var errorDescription: String? {
            switch self {
            case .unavailable: "Shared plans need you signed in, and test mode off."
            case .tooMany: "You're hosting a lot of plans already. Finish or cancel one first."
            case .tooLate: "That just changed. Pull down to see the latest."
            case .notFound: "That plan isn't there anymore."
            case .noNudgesLeft: "You've used all 3 nudges for this plan."
            case .server(let code): "Something went wrong (\(code)). Try again in a bit."
            }
        }
    }

    // MARK: - Loading

    func load() async {
        guard isAvailable else { return }
        isLoading = true
        defer { isLoading = false }
        /// gone: occasions I'm off because the host and I parted ways (block or unfriend).
        struct Response: Decodable { let plans: [SharedPlan]; var gone: [String]? = nil }
        guard let (data, code) = try? await send("v1/plans", method: "GET"), code == 200,
              let response = try? JSONDecoder().decode(Response.self, from: data) else { return }
        // Every 20 seconds while open: unchanged plans redraw nothing. The calendar still
        // follows them, which only writes when something differs.
        if plans != response.plans { plans = response.plans }
        PlanCalendar.reconcile(plans, store: store)
        // Gone as if it never existed: off my calendar too, and it doesn't come back.
        PlanCalendar.removeGone(response.gone ?? [], store: store)
    }

    /// The link guests open: this server's address plus the plan's token.
    func shareURL(for plan: SharedPlan) -> URL? {
        guard let token = plan.link, let base = sync.config?.baseURL else { return nil }
        return base.appendingPathComponent("p").appendingPathComponent(token)
    }

    // MARK: - Making one

    @discardableResult
    func create(_ draft: SharedPlanDraft) async throws -> SharedPlan {
        let plan: SharedPlan = try await planCall("v1/plans", draft.wire())
        TipLog.markUsed(.occasion)
        return plan
    }

    func invite(_ plan: SharedPlan, friends: [String]) async throws {
        struct Body: Encodable { let id: String; let friends: [String] }
        try await planCall("v1/plans/invite", Body(id: plan.id, friends: friends))
    }

    /// Turns the link on or off, or makes a new one (the old one stops working).
    /// The address, the area people see before they can see it, and who can see it.
    func setAddress(_ plan: SharedPlan, address: String, area: String, everyone: Bool) async throws {
        struct Body: Encodable { let id: String; let address: String?; let area: String?; let addressMode: String }
        func clean(_ text: String) -> String? {
            let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
            return value.isEmpty ? nil : value
        }
        try await planCall("v1/plans/edit", Body(id: plan.id, address: clean(address), area: clean(area),
                                                 addressMode: everyone ? "everyone" : "approve"))
    }

    // MARK: - 58 Editing after it's made

    /// The host changes the name, emoji, day, time or place: the same plan, everyone told.
    /// Only what changed is sent. A new day or time asks everyone "Still going?".
    func edit(_ plan: SharedPlan, title: String, emoji: String, fixed: [SharedPlan.Kind: SharedPlan.Option]) async throws {
        struct Body: Encodable {
            let id: String; let title: String?; let emoji: String?; let fixed: [String: SharedPlan.Option]?
        }
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let emoji = emoji.trimmingCharacters(in: .whitespacesAndNewlines)
        let changed = fixed.filter { kind, option in
            let now: SharedPlan.Option? = switch kind {
            case .day: plan.final.day
            case .time: plan.final.time
            case .place: plan.final.place
            case .other: plan.final.other
            }
            return now?.label != option.label || now?.value != option.value
        }
        let wire = Dictionary(uniqueKeysWithValues: changed.map { ($0.key.rawValue, SharedPlan.Option(label: $0.value.label, value: $0.value.value)) })
        try await planCall("v1/plans/edit", Body(
            id: plan.id, title: title.isEmpty || title == plan.title ? nil : title,
            emoji: emoji == plan.emoji ? nil : emoji, fixed: wire.isEmpty ? nil : wire))
    }

    /// 58.4: add or take away options while people vote. Votes so far stay.
    func editOptions(_ plan: SharedPlan, question: Int, add: [SharedPlan.Option], remove: [Int]) async throws {
        struct Body: Encodable { let id: String; let idx: Int; let add: [SharedPlan.Option]; let remove: [Int] }
        try await planCall("v1/plans/options", Body(id: plan.id, idx: question,
                                                    add: add.map { .init(label: $0.label, value: $0.value) }, remove: remove))
    }

    /// 58.1 "Start over with a new vote": same plan and questions, everyone votes again.
    func restart(_ plan: SharedPlan) async throws {
        try await planCall("v1/plans/restart", IdBody(id: plan.id))
    }

    func setLink(_ plan: SharedPlan, on: Bool, renew: Bool = false) async throws {
        struct Body: Encodable { let id: String; let on: Bool; let renew: Bool }
        let (data, code) = try await send("v1/plans/link", encodable: Body(id: plan.id, on: on, renew: renew))
        try check(code)
        struct Response: Decodable { let link: String? }
        let link = try JSONDecoder().decode(Response.self, from: data).link
        if let index = plans.firstIndex(where: { $0.id == plan.id }) { plans[index].link = link }
    }

    // MARK: - Voting and RSVP

    func vote(_ plan: SharedPlan, _ votes: [Int: [Int]]) async throws {
        struct Body: Encodable { let id: String; let votes: [String: [Int]] }
        try await planCall("v1/plans/vote", Body(id: plan.id, votes: Dictionary(uniqueKeysWithValues: votes.map { (String($0.key), $0.value) })))
    }

    /// Yes, maybe or can't go. `keep`: a can't-go stays on my calendar crossed out
    /// (nil: my setting); false takes it off ("Remove from my calendar").
    func rsvp(_ plan: SharedPlan, _ answer: SharedPlan.Rsvp, keep: Bool? = nil) async throws {
        struct Body: Encodable { let id: String; let rsvp: String }
        if answer == .no, !(keep ?? CantGo.keepsWithoutAsking) {
            PlanCalendar.takeOff(plan.id, store: store)
        } else if answer != .no {
            // Taken off before: going (or maybe) puts it back.
            PlanCalendar.allowAgain(plan.id)
        }
        try await planCall("v1/plans/rsvp", Body(id: plan.id, rsvp: answer.rawValue))
    }

    /// "I'm on my way" (45): the others going are told once. Never where I am.
    /// From a maybe, it's a yes first: I'm clearly going.
    func onMyWay(_ plan: SharedPlan) async throws {
        if plan.me.rsvp != .yes { try await rsvp(plan, .yes) }
        try await planCall("v1/plans/onmyway", IdBody(id: plan.id))
    }

    func askAddress(_ plan: SharedPlan) async throws { try await planCall("v1/plans/address", IdBody(id: plan.id)) }

    /// "+ Add friend" for someone on the same plan (34.21): a friend request, no code needed.
    func befriend(_ person: SharedPlan.Person, on plan: SharedPlan) async throws {
        struct Body: Encodable { let id: String; let who: String }
        let (_, code) = try await send("v1/plans/befriend", encodable: Body(id: plan.id, who: person.id))
        try check(code)
        await Friends.shared.load()
    }

    /// The shared plan an item on my calendar came from.
    func plan(forItem itemId: String) -> SharedPlan? {
        guard itemId.hasPrefix("shared-") else { return nil }
        return plans.first { itemId.hasPrefix(PlanCalendar.prefix($0.id)) }
    }

    func leave(_ plan: SharedPlan) async throws {
        let (_, code) = try await send("v1/plans/leave", encodable: IdBody(id: plan.id))
        try check(code)
        plans.removeAll { $0.id == plan.id }
        PlanCalendar.reconcile(plans, store: store)
    }

    /// Joining by a link someone sent me, or moving my guest votes over with my code.
    func join(token: String, code guestCode: String? = nil) async throws -> SharedPlan {
        struct Body: Encodable { let token: String; let code: String? }
        return try await planCall(guestCode == nil ? "v1/plans/join" : "v1/plans/claim", Body(token: token, code: guestCode))
    }

    // MARK: - Host

    func nextRound(_ plan: SharedPlan) async throws { try await planCall("v1/plans/next", IdBody(id: plan.id)) }

    enum Decision {
        case top, topThree, pick(Int), options([SharedPlan.Option])
    }

    func decide(_ plan: SharedPlan, question: Int, _ decision: Decision) async throws {
        struct Body: Encodable {
            let id: String; let idx: Int; let how: String; let option: Int?; let options: [SharedPlan.Option]?
        }
        let body: Body = switch decision {
        case .top: Body(id: plan.id, idx: question, how: "top", option: nil, options: nil)
        case .topThree: Body(id: plan.id, idx: question, how: "top3", option: nil, options: nil)
        case .pick(let option): Body(id: plan.id, idx: question, how: "pick", option: option, options: nil)
        case .options(let options): Body(id: plan.id, idx: question, how: "options", option: nil, options: options)
        }
        try await planCall("v1/plans/decide", body)
    }

    func setAdvance(_ plan: SharedPlan, _ advance: SharedPlan.Advance) async throws {
        struct Body: Encodable { let id: String; let advance: String }
        try await planCall("v1/plans/advance", Body(id: plan.id, advance: advance.rawValue))
    }

    func nudge(_ plan: SharedPlan) async throws {
        let (data, code) = try await send("v1/plans/nudge", encodable: IdBody(id: plan.id))
        if code == 429 { throw PlanError.noNudgesLeft }
        try check(code)
        keep(data)
    }

    /// O4: 👋 the host when it's waiting on them (no clear win, or rounds moved by hand). Once a round.
    func nudgeHost(_ plan: SharedPlan) async throws { try await planCall("v1/plans/nudgehost", IdBody(id: plan.id)) }

    func remove(_ person: SharedPlan.Person, from plan: SharedPlan) async throws {
        struct Body: Encodable { let id: String; let who: String }
        try await planCall("v1/plans/remove", Body(id: plan.id, who: person.id))
    }

    func approveAddress(for person: SharedPlan.Person, in plan: SharedPlan) async throws {
        struct Body: Encodable { let id: String; let who: String }
        try await planCall("v1/plans/approve", Body(id: plan.id, who: person.id))
    }

    func cancel(_ plan: SharedPlan) async throws {
        let (_, code) = try await send("v1/plans/cancel", encodable: IdBody(id: plan.id))
        try check(code)
        if let index = plans.firstIndex(where: { $0.id == plan.id }) { plans[index].state = .cancelled }
        PlanCalendar.reconcile(plans, store: store)
    }

    // MARK: - Helpers

    private struct IdBody: Encodable { let id: String }

    /// Sends, and keeps the plan the server answers with.
    @discardableResult
    private func planCall(_ path: String, _ body: any Encodable) async throws -> SharedPlan {
        let (data, code) = try await send(path, encodable: body)
        try check(code)
        guard let plan = keep(data) else { throw PlanError.server(code) }
        return plan
    }

    @discardableResult
    private func keep(_ data: Data) -> SharedPlan? {
        struct Response: Decodable { let plan: SharedPlan? }
        guard let plan = (try? JSONDecoder().decode(Response.self, from: data))?.plan else { return nil }
        if let index = plans.firstIndex(where: { $0.id == plan.id }) { plans[index] = plan } else { plans.insert(plan, at: 0) }
        PlanCalendar.reconcile(plans, store: store)
        return plan
    }

    private func check(_ code: Int) throws {
        switch code {
        case 200: return
        case 404: throw PlanError.notFound
        case 409: throw PlanError.tooLate
        case 429: throw PlanError.tooMany
        default: throw PlanError.server(code)
        }
    }

    private func send(_ path: String, method: String = "POST", encodable: (any Encodable)? = nil) async throws -> (Data, Int) {
        guard isAvailable, let config = sync.config else { throw PlanError.unavailable }
        var request = URLRequest(url: config.baseURL.appendingPathComponent(path))
        request.httpMethod = method
        request.timeoutInterval = 20
        request.setValue("Bearer \(config.token)", forHTTPHeaderField: "Authorization")
        if let encodable {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONEncoder().encode(encodable)
        }
        do {
            let (data, response) = try await session.data(for: request)
            return (data, (response as? HTTPURLResponse)?.statusCode ?? 0)
        } catch {
            // Offline: answers and invites wait on the phone and go once it's back (X2).
            try FriendOutbox.hold(path, body: request.httpBody, after: error)
        }
    }

    func signedOut() { plans = [] }
}

/// A plan as the server shows it to me (plans.ts `view`).
struct SharedPlan: Codable, Equatable, Identifiable {
    enum Mode: String, Codable { case once, rounds, rsvp }
    enum Advance: String, Codable { case auto, manual }
    enum State: String, Codable { case voting, stuck, decided, cancelled }
    enum Rsvp: String, Codable, CaseIterable { case yes, maybe, no }
    enum Kind: String, Codable, CaseIterable { case day, time, place, other }

    struct Option: Codable, Equatable, Hashable {
        var label: String
        /// "2026-12-20" for a day, "11:00" for a time; nil for anything else.
        var value: String?
        var voters: [String]?
    }

    struct Question: Codable, Equatable, Identifiable {
        let idx: Int
        let kind: Kind
        let text: String
        let winner: Int?
        let open: Bool
        let options: [Option]
        var id: Int { idx }
        var winningOption: Option? { winner.flatMap { options.indices.contains($0) ? options[$0] : nil } }
        func votes(_ index: Int) -> Int { options[index].voters?.count ?? 0 }
        /// The option with the most votes (first on a tie), nil with no votes.
        var leader: Int? {
            let counts = options.indices.map(votes)
            guard let most = counts.max(), most > 0 else { return nil }
            return counts.firstIndex(of: most)
        }
    }

    struct Person: Codable, Equatable, Identifiable {
        /// "a:<account id>" or "g:<guest id>".
        let id: String
        let accountId: String?
        let name: String
        let guest: Bool
        let host: Bool
        let rsvp: Rsvp?
        let voted: Bool
        /// Host only.
        let wantsAddress: Bool?
        let addressOk: Bool?
        /// 45: tapped "On my way" (while still going). Never where they are.
        var onTheWay: Bool? = nil
        /// O9: "#1234", only when someone else on the plan has the same first name.
        var tag: String? = nil
    }

    struct Host: Codable, Equatable { let id: String; let name: String }

    struct Me: Codable, Equatable {
        let rsvp: Rsvp?
        let askedAddress: Bool
        let canSeeAddress: Bool
        let votes: [String: [Int]]
        /// 58.3, O8: what I'd said before a new day or time asked me again. It still stands.
        var oldRsvp: Rsvp? = nil
        /// O4: it's waiting on the host, and I haven't 👋'd them this round.
        var canNudgeHost: Bool? = nil
    }

    /// 58.3: the last change to the day or time ("Sat 19 7 PM" → "Sun 20 6 PM").
    struct Change: Codable, Equatable {
        let by: String
        /// "day", "time" or "when" (both).
        let what: String
        let from: String
        let to: String
        let at: String
    }

    struct Final: Codable, Equatable {
        let day: Option?
        let time: Option?
        let place: Option?
        let other: Option?
    }

    let id: String
    let title: String
    let emoji: String
    let mode: Mode
    let advance: Advance
    var state: State
    let round: Int
    let rounds: Int
    let startsAt: String
    let endsAt: String?
    let roundStartedAt: String?
    let roundEndsAt: String?
    let expected: Int
    let tz: String
    let host: Host
    let isHost: Bool
    let questions: [Question]
    let final: Final
    let people: [Person]
    let address: String?
    let area: String?
    /// Host only.
    let addressMode: String?
    var link: String?
    let nudgesLeft: Int?
    let me: Me
    var change: Change? = nil

    /// The server counts rounds from 0; people count from 1.
    var roundNumber: Int { round + 1 }
    var fullTitle: String { emoji.isEmpty ? title : "\(title) \(emoji)" }
    var openQuestions: [Question] { questions.filter(\.open) }
    func myVotes(_ question: Question) -> [Int] { me.votes[String(question.idx)] ?? [] }
    var iVotedOnOpen: Bool { openQuestions.allSatisfy { me.votes[String($0.idx)] != nil } }
    var voters: [Person] { people.filter(\.voted) }
    /// A clear win is at least half of "about how many people".
    var clearWinAt: Int { (expected + 1) / 2 }
    func person(_ id: String) -> Person? { people.first { $0.id == id } }

    var going: [Person] { people.filter { $0.rsvp == .yes } }

    /// 45: "🚗 On the way" shows until the plan starts, then goes away.
    func isOnTheWay(_ person: Person, now: Date = .now) -> Bool {
        guard person.onTheWay == true, let start, !start.allDay else { return false }
        return now < start.date
    }

    /// 45: "🚗 I'm on my way" shows from an hour before, if I said yes and others are going too.
    func showsOnMyWay(me accountId: String?, now: Date = .now) -> Bool {
        guard state == .decided, me.rsvp == .yes, let start, !start.allDay else { return false }
        guard going.contains(where: { $0.accountId != accountId }) else { return false }
        return now >= start.date.addingTimeInterval(-SharedPlan.onMyWayLead) && now < start.date
    }

    static let onMyWayLead: TimeInterval = 3600
    var maybe: [Person] { people.filter { $0.rsvp == .maybe } }

    /// When this plan's round (or the poll) ends.
    var deadline: Date? {
        (advance == .auto ? roundEndsAt ?? endsAt : endsAt).flatMap { ISO8601DateFormatter.withFraction.date(from: $0) }
    }

    /// The decided start, in the host's time zone: the day plus the time (or the whole day).
    var start: (date: Date, allDay: Bool)? {
        guard let day = final.day?.value else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: tz) ?? .current
        let parts = day.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        var components = DateComponents(year: parts[0], month: parts[1], day: parts[2])
        if let time = final.time?.value {
            let hm = time.split(separator: ":").compactMap { Int($0) }
            guard hm.count == 2 else { return nil }
            components.hour = hm[0]
            components.minute = hm[1]
        }
        guard let date = calendar.date(from: components) else { return nil }
        return (date, final.time?.value == nil)
    }

    /// "Sun 20 · 11 AM · Marlowe's".
    var summary: String {
        [final.day?.label, final.time?.label, final.place?.label].compactMap { $0 }.joined(separator: " · ")
    }
}

extension ISO8601DateFormatter {
    static let withFraction: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()
}

/// What the New plan screens fill in (34.10, 34.18, 34.2), sent as POST /v1/plans.
struct SharedPlanDraft: Equatable {
    struct Question: Equatable, Identifiable {
        var id = UUID()
        var kind: SharedPlan.Kind
        var text: String
        var options: [SharedPlan.Option]
    }

    var id = "plan-\(UUID().uuidString.lowercased())"
    var title = ""
    var emoji = "🎉"
    var inRounds = true
    var questions: [Question] = []
    /// How long the whole poll lasts.
    var length: TimeInterval = 7 * 86_400
    var automatic = true
    var expected = 10
    var invite: Set<String> = []
    var link = false
    var address = ""
    var area = ""
    var everyoneSeesAddress = false
    /// 🎊 Occasion with the day set (37.6): no voting, people just answer Yes · Maybe · Can't go.
    var dayIsSet = false
    /// The set day, and its time (nil: all day). Used when `dayIsSet`.
    var day = Calendar.current.startOfDay(for: Date())
    var time: Date?
    var place = ""

    var isReady: Bool {
        if dayIsSet { return !title.trimmingCharacters(in: .whitespaces).isEmpty }
        return !title.trimmingCharacters(in: .whitespaces).isEmpty && !questions.isEmpty
            && questions.allSatisfy { $0.options.count >= 2 && !$0.text.trimmingCharacters(in: .whitespaces).isEmpty }
    }

    struct Wire: Encodable {
        struct Q: Encodable { let kind: String; let text: String; let options: [SharedPlan.Option] }
        let id, title, emoji, mode, advance, endsAt, tz: String
        let expected: Int
        let questions: [Q]
        let invite: [String]
        let link: Bool
        let address: String?
        let area: String?
        let addressMode: String
        /// What's already decided (Day's set): day, time, place.
        let fixed: [String: SharedPlan.Option]?
    }

    func wire(now: Date = Date(), timeZone: TimeZone = .current) -> Wire {
        func clean(_ text: String) -> String? {
            let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
            return value.isEmpty ? nil : value
        }
        var fixed: [String: SharedPlan.Option]?
        if dayIsSet {
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = timeZone
            var set = ["day": SharedPlan.Option(label: AddDraft.dayLabel(day, calendar: calendar), value: Self.dayValue(day, calendar))]
            if let time {
                set["time"] = SharedPlan.Option(label: AddDraft.timeLabel(time, calendar: calendar), value: Self.timeValue(time, calendar))
            }
            if let place = clean(place) { set["place"] = SharedPlan.Option(label: String(place.prefix(60))) }
            fixed = set
        }
        return Wire(
            id: id, title: title.trimmingCharacters(in: .whitespacesAndNewlines), emoji: emoji,
            mode: dayIsSet ? "rsvp" : inRounds && questions.count > 1 ? "rounds" : "once", advance: automatic ? "auto" : "manual",
            endsAt: ISO8601DateFormatter.withFraction.string(from: now.addingTimeInterval(length)), tz: timeZone.identifier,
            expected: max(2, expected),
            questions: dayIsSet ? [] : questions.map { .init(kind: $0.kind.rawValue, text: $0.text, options: $0.options.map { .init(label: $0.label, value: $0.value) }) },
            invite: invite.sorted(), link: link, address: clean(address), area: clean(area),
            addressMode: everyoneSeesAddress ? "everyone" : "approve", fixed: fixed)
    }

    /// "2026-12-19" in that calendar.
    static func dayValue(_ day: Date, _ calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: day)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    /// "19:00" in that calendar.
    static func timeValue(_ time: Date, _ calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.hour, .minute], from: time)
        return String(format: "%02d:%02d", parts.hour ?? 0, parts.minute ?? 0)
    }

    /// The rounds' dates, split like the server does (34.18): each round gets an even share.
    func rounds(from now: Date = Date()) -> [(start: Date, end: Date)] {
        let count = inRounds ? max(questions.count, 1) : 1
        let slice = length / Double(count)
        return (0..<count).map { (now.addingTimeInterval(slice * Double($0)), now.addingTimeInterval(slice * Double($0 + 1))) }
    }
}
