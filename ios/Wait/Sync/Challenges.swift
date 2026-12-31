import Observation
import UIKit

/// Habit challenges with friends: "Gym with Angel, 6 weeks, loser buys coffee".
/// The server keeps the score and sends the results (backend/src/challenges.ts); the plan
/// is docs/CHALLENGES.md. Hidden until the server says it's on (`on: true`), so nothing
/// shows while it's being built.
///
/// Logging: each person links one of their own habits. Whatever logs that habit (Home,
/// the chat, My places, the evening check-in) also logs the challenge: `reconcile()`
/// sends the days that changed, after every change to the store.
@MainActor
@Observable
final class Challenges {
    static let shared = Challenges(sync: .shared, store: .shared)

    private(set) var challenges: [Challenge] = []
    /// The server shows challenges to me (on for everyone, or I'm the owner trying them).
    private(set) var isOn = false
    private(set) var isLoading = false
    /// The first load since launch (or sign-in) is done, even if it failed.
    private(set) var hasLoaded = false

    private let sync: SyncService
    private let store: ItemStore
    private let session: URLSession
    private let defaults: UserDefaults
    @ObservationIgnored private var reconciling: Task<Void, Never>?

    init(sync: SyncService, store: ItemStore, session: URLSession = .shared, defaults: UserDefaults = .standard) {
        self.sync = sync
        self.store = store
        self.session = session
        self.defaults = defaults
    }

    var isAvailable: Bool { !store.isTesting && sync.config != nil && sync.isBuiltIn }
    /// Shown in the app: signed in and turned on by the server.
    var isShown: Bool { isAvailable && isOn }

    var myId: String? { Account.shared.accountId }

    func challenge(_ id: String) -> Challenge? { challenges.first { $0.id == id } }

    /// Running ones I'm in, then invites waiting on me, then the ones that ended.
    var running: [Challenge] { challenges.filter { $0.state == .on && $0.status(of: myId) == .in } }
    var invites: [Challenge] { challenges.filter { $0.state == .on && $0.status(of: myId) == .invited } }
    var ended: [Challenge] { challenges.filter { $0.state == .done } }

    /// Proof still to add today for this habit: a running challenge with photos where today
    /// counts and I haven't sent one.
    func proofWanted(for habit: Habit, day: String) -> Challenge? {
        guard isShown, let me = myId else { return nil }
        return linked(to: habit).first { c in
            c.photos && c.covers(day) && c.hasStarted && c.check(me, day: day)?.photoId == nil
        }
    }

    /// The running challenges this habit counts for.
    func linked(to habit: Habit) -> [Challenge] {
        running.filter { $0.person(myId)?.habit == habit.id }
    }

    // MARK: - On the calendar

    /// My habits in any running challenge.
    func calendarHabitIds() -> Set<String> {
        guard isShown else { return [] }
        return Set(running.compactMap { $0.person(myId)?.habit }.filter { !$0.isEmpty })
    }

    /// My habits in a challenge that runs on this day ("2027-01-06").
    func calendarHabitIds(on day: String) -> Set<String> {
        guard isShown else { return [] }
        return Set(running.filter { $0.covers(day) }.compactMap { $0.person(myId)?.habit }.filter { !$0.isEmpty })
    }

    /// The day's 🏆 on the calendar: the first challenge running that day, and whether I logged it.
    func calendarTag(on day: String) -> (title: String, done: Bool)? {
        guard isShown, let challenge = running.first(where: { $0.covers(day) }) else { return nil }
        let done = myId.map { challenge.check($0, day: day) != nil } ?? false
        return (challenge.title, done)
    }

    enum ChallengeError: LocalizedError {
        case unavailable, needsPlus, tooMany, started, closed, notFound, noNudgesLeft, server(Int)

        var errorDescription: String? {
            switch self {
            case .unavailable: "Challenges need you signed in, and test mode off."
            case .needsPlus: "Hosting a challenge comes with Plus. Joining one is free."
            case .tooMany: "You're hosting 3 challenges already. Finish or cancel one first."
            case .started: "Week 1 is over, so this one can't change anymore."
            case .closed: "That day can't be changed anymore."
            case .notFound: "That challenge isn't there anymore."
            case .noNudgesLeft: "You've used your 3 nudges this week."
            case .server(let code): "Something went wrong (\(code)). Try again in a bit."
            }
        }
    }

    // MARK: - Loading

    func load() async {
        guard isAvailable else { return }
        isLoading = true
        defer { isLoading = false; hasLoaded = true }
        struct Response: Decodable { let on: Bool; let challenges: [Challenge] }
        guard let (data, code) = try? await send("v1/challenges", method: "GET"), code == 200,
              let response = try? JSONDecoder().decode(Response.self, from: data) else { return }
        if isOn != response.on { isOn = response.on }
        // This runs every 20 seconds while the app is open: when nothing changed, nothing
        // is redrawn and nothing is re-planned. (A habit logged here still reconciles,
        // through the store's onChange.)
        guard challenges != response.challenges else { return }
        challenges = response.challenges
        reconcileSoon()
        ChallengeNotifications.sync()
        // A new badge: friends see it if I show them.
        await ChallengeBadges.share()
    }

    func signedOut() {
        challenges = []
        photos = [:]
        isOn = false
        defaults.removeObject(forKey: Self.sentKey)
    }

    // MARK: - Starting one

    @discardableResult
    func create(_ draft: ChallengeDraft) async throws -> Challenge {
        let challenge = try await call("v1/challenges", draft.wire(id: UUID().uuidString, now: Date(), timeZone: .current))
        reconcileSoon()
        return challenge
    }

    func invite(_ challenge: Challenge, friends: [String]) async throws {
        struct Body: Encodable { let id: String; let friends: [String] }
        try await call("v1/challenges/invite", Body(id: challenge.id, friends: friends))
    }

    /// Yes with my own goal and habit, or no thanks (quiet: the host just sees me gone).
    func answer(_ challenge: Challenge, join: Bool, goal: Int? = nil, habit: Habit? = nil) async throws {
        struct Body: Encodable { let id: String; let join: Bool; let goal: Int?; let habit: String? }
        if join {
            try await call("v1/challenges/answer", Body(id: challenge.id, join: true, goal: goal, habit: habit?.id ?? ""))
            reconcileSoon()
        } else {
            let (_, code) = try await send("v1/challenges/answer", encodable: Body(id: challenge.id, join: false, goal: nil, habit: nil))
            try check(code)
            challenges.removeAll { $0.id == challenge.id }
        }
    }

    func setGoal(_ challenge: Challenge, goal: Int, habit: Habit?) async throws {
        struct Body: Encodable { let id: String; let goal: Int; let habit: String }
        try await call("v1/challenges/goal", Body(id: challenge.id, goal: goal, habit: habit?.id ?? ""))
        reconcileSoon()
    }

    /// B3: the host leaves and someone still in it becomes the host. It goes on for everyone else.
    func handOver(_ challenge: Challenge, to personId: String) async throws {
        struct Body: Encodable { let id: String; let handTo: String }
        let (_, code) = try await send("v1/challenges/leave", encodable: Body(id: challenge.id, handTo: personId))
        try check(code)
        challenges.removeAll { $0.id == challenge.id }
    }

    /// Leaving; for the host, that's cancelling it for everyone.
    func leave(_ challenge: Challenge) async throws {
        let path = challenge.host == myId ? "v1/challenges/cancel" : "v1/challenges/leave"
        let (_, code) = try await send(path, encodable: IdBody(id: challenge.id))
        try check(code)
        challenges.removeAll { $0.id == challenge.id }
    }

    // MARK: - Day to day

    /// Logs or un-logs a day for me. Most logging comes from the linked habit instead.
    /// `tags` (up to 4, like "Leg day") replace the day's tags; nil keeps them.
    func log(_ challenge: Challenge, day: String, done: Bool, tags: [String]? = nil) async throws {
        struct Body: Encodable { let id: String; let day: String; let done: Bool; let tags: [String]? }
        do {
            try await call("v1/challenges/log", Body(id: challenge.id, day: day, done: done, tags: tags))
        } catch ChallengeError.started {
            throw ChallengeError.closed
        }
        markSent(challenge.id, day: day, done)
    }

    func pause(_ challenge: Challenge, week: Int, on: Bool) async throws {
        struct Body: Encodable { let id: String; let week: Int; let on: Bool }
        try await call("v1/challenges/pause", Body(id: challenge.id, week: week, on: on))
    }

    func nudge(_ challenge: Challenge, _ person: Challenge.Person) async throws {
        struct Body: Encodable { let id: String; let to: String }
        try await call("v1/challenges/nudge", Body(id: challenge.id, to: person.id))
    }

    /// "Already paid up" for a week's stake I owed.
    func settle(_ challenge: Challenge, week: Int) async throws {
        struct Body: Encodable { let id: String; let week: Int }
        try await call("v1/challenges/settle", Body(id: challenge.id, week: week))
    }

    // MARK: - Proof photos and reactions

    /// Photos I've loaded, by id. They're small, and only for challenges I'm in.
    private(set) var photos: [String: UIImage] = [:]
    static let reactions = ["💪", "🔥", "😤", "👀", "👑", "😭"]

    /// Proof for a day I logged: made small here (about 1,080 px, location and camera
    /// details gone), then sent. The host's plan covers it.
    func sendProof(_ challenge: Challenge, day: String, image: UIImage) async throws {
        guard let jpeg = Self.proofJPEG(image) else { throw ChallengeError.server(0) }
        // Right after a tap on Home the day may not have reached the server yet: log it first.
        // A photo logs the day too, on the habit as well (or the next sync would take it back).
        if let me = myId, (self.challenge(challenge.id) ?? challenge).check(me, day: day) == nil {
            if let habitId = challenge.person(me)?.habit, let habit = store.habits.first(where: { $0.id == habitId }),
               let date = ChallengeDays.localDate(day, calendar: .current) {
                store.setCheck(habit, on: date, checked: true)
            }
            try await log(challenge, day: day, done: true)
        }
        struct Body: Encodable { let id: String; let day: String; let jpeg: String }
        let (data, code) = try await send("v1/challenges/photo", encodable: Body(id: challenge.id, day: day, jpeg: jpeg.base64EncodedString()))
        if code == 409 { throw ChallengeError.closed }
        try check(code)
        struct Response: Decodable { let photoId: String }
        if let id = (try? JSONDecoder().decode(Response.self, from: data))?.photoId, let small = UIImage(data: jpeg) {
            photos[id] = small
        }
        await load()
    }

    /// About 1,080 px on the long side, under ~280 KB, as a fresh JPEG (no metadata).
    nonisolated static func proofJPEG(_ image: UIImage) -> Data? {
        let small = CaptureImage.resized(image, maxSide: 1080)
        for quality in [0.7, 0.55, 0.4, 0.3] {
            if let data = small.jpegData(compressionQuality: quality), data.count < 280_000 { return data }
        }
        return nil
    }

    /// Loads a photo once; nil if it's gone or I can't see it.
    func photo(_ challenge: Challenge, id: String) async -> UIImage? {
        if let image = photos[id] { return image }
        struct Body: Encodable { let id: String; let photoId: String }
        struct Response: Decodable { let jpeg: String }
        guard let (data, code) = try? await send("v1/challenges/photos", encodable: Body(id: challenge.id, photoId: id)), code == 200,
              let jpeg = (try? JSONDecoder().decode(Response.self, from: data)).flatMap({ Data(base64Encoded: $0.jpeg) }),
              let image = UIImage(data: jpeg) else { return nil }
        photos[id] = image
        return image
    }

    /// 💪 on someone's check-in, or nil to take mine back.
    func react(_ challenge: Challenge, to check: Challenge.Check, emoji: String?) async throws {
        struct Body: Encodable { let id: String; let owner: String; let day: String; let emoji: String? }
        try await call("v1/challenges/react", Body(id: challenge.id, owner: check.who, day: check.day, emoji: emoji))
    }

    /// The host keeps up to 6 photos after the end (within 14 days).
    func keep(_ challenge: Challenge, photos ids: [String]) async throws {
        struct Body: Encodable { let id: String; let photos: [String] }
        try await call("v1/challenges/keep", Body(id: challenge.id, photos: Array(ids.prefix(6))))
    }

    // MARK: - Habit logs go to the challenge

    /// Soon after a change, so a burst of changes sends once.
    func reconcileSoon() {
        reconciling?.cancel()
        reconciling = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            await self?.reconcile()
        }
    }

    /// Sends the days my linked habit has that the challenge doesn't, and takes back the
    /// ones I un-logged here. Days the server won't take anymore are skipped.
    func reconcile(now: Date = Date(), calendar: Calendar = .current) async {
        guard isShown, let me = myId else { return }
        let today = Habits.dayKey(now, calendar: calendar)
        for challenge in running {
            guard let habitId = challenge.person(me)?.habit, !habitId.isEmpty,
                  let habit = store.habits.first(where: { $0.id == habitId }) else { continue }
            // A twin with the same name ("Gym" made again for the challenge) counts too, so
            // logging the one on Home always reaches it. While week 1 is open, the challenge
            // moves to the older one and the empty twin goes away.
            let twins = ChallengeSync.twins(of: habit, in: store.habits)
            if challenge.stillOpen, let older = twins.first(where: { $0.createdAt < habit.createdAt }),
               store.checkedDays(habit).isEmpty, let mine = challenge.person(me) {
                if (try? await setGoal(challenge, goal: mine.goal, habit: older)) != nil {
                    store.deleteHabit(habit)
                    continue  // setGoal reconciles again with the new habit
                }
            }
            let days = ([habit] + twins).reduce(into: Set<String>()) { $0.formUnion(store.checkedDays($1)) }
            let change = ChallengeSync.changes(challenge, me: me, habitDays: days,
                                               sent: sentDays(challenge.id), today: today)
            for day in change.log { try? await log(challenge, day: day, done: true) }
            for day in change.unlog { try? await log(challenge, day: day, done: false) }
        }
    }

    private static let sentKey = "challengeSentDays"

    /// "challenge id|day" for each day this phone logged, so un-logging the habit here takes
    /// it back (and a day logged on another phone isn't taken back before the backup comes).
    private func sentDays(_ id: String) -> Set<String> {
        Set((defaults.stringArray(forKey: Self.sentKey) ?? []).compactMap { entry in
            let parts = entry.split(separator: "|", maxSplits: 1).map(String.init)
            return parts.count == 2 && parts[0] == id ? parts[1] : nil
        })
    }

    private func markSent(_ id: String, day: String, _ done: Bool) {
        var all = defaults.stringArray(forKey: Self.sentKey) ?? []
        let entry = "\(id)|\(day)"
        all.removeAll { $0 == entry }
        if done { all.append(entry) }
        // Only the latest few hundred matter: older days are closed anyway.
        defaults.set(Array(all.suffix(400)), forKey: Self.sentKey)
    }

    // MARK: - Calls

    private struct IdBody: Encodable { let id: String }

    /// Sends, and keeps the challenge the server answers with.
    @discardableResult
    private func call(_ path: String, _ body: any Encodable) async throws -> Challenge {
        let (data, code) = try await send(path, encodable: body)
        try check(code)
        struct Response: Decodable { let challenge: Challenge? }
        guard let challenge = (try? JSONDecoder().decode(Response.self, from: data))?.challenge else { throw ChallengeError.server(code) }
        if let index = challenges.firstIndex(where: { $0.id == challenge.id }) {
            challenges[index] = challenge
        } else {
            challenges.insert(challenge, at: 0)
        }
        return challenge
    }

    private func check(_ code: Int) throws {
        switch code {
        case 200: return
        case 402: throw ChallengeError.needsPlus
        case 404: throw ChallengeError.notFound
        case 409: throw ChallengeError.started
        case 429: throw ChallengeError.tooMany
        default: throw ChallengeError.server(code)
        }
    }

    private func send(_ path: String, method: String = "POST", encodable: (any Encodable)? = nil) async throws -> (Data, Int) {
        guard isAvailable, let config = sync.config else { throw ChallengeError.unavailable }
        var request = URLRequest(url: config.baseURL.appendingPathComponent(path))
        request.httpMethod = method
        request.timeoutInterval = 20
        request.setValue("Bearer \(config.token)", forHTTPHeaderField: "Authorization")
        if let encodable {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONEncoder().encode(encodable)
        }
        let (data, response) = try await session.data(for: request)
        return (data, (response as? HTTPURLResponse)?.statusCode ?? 0)
    }
}

/// A challenge as the server shows it to me (challenges.ts `view`).
struct Challenge: Codable, Equatable, Identifiable {
    enum Mode: String, Codable, CaseIterable, Identifiable {
        case goal, most, owe, team
        var id: String { rawValue }

        var title: String {
            switch self {
            case .goal: "Own goal"
            case .most: "Most days"
            case .owe: "Hit it or owe"
            case .team: "Team"
            }
        }

        var emoji: String {
            switch self {
            case .goal: "🎯"
            case .most: "🏁"
            case .owe: "🤝"
            case .team: "🙌"
            }
        }

        var detail: String {
            switch self {
            case .goal: "Closest to your own goal wins the week. Everyone who hits it wins."
            case .most: "The most days wins the week. Ties are ties."
            case .owe: "No race. Miss your goal and you owe the stake."
            case .team: "Nobody loses. A week counts when everyone hits their goal."
            }
        }
    }

    enum State: String, Codable { case on, done, cancelled }
    enum Status: String, Codable { case invited, `in`, declined, left }
    enum PhotoAccess: String, Codable { case all, kept, none }

    struct Person: Codable, Equatable, Identifiable {
        let id: String
        let name: String
        let status: Status
        let goal: Int
        /// The id of their own habit that logs this (on their phone).
        let habit: String?
        /// The one week they paused (0-based), if any.
        let pausedWeek: Int?
    }

    struct Reaction: Codable, Equatable {
        let from: String
        let emoji: String
    }

    struct Check: Codable, Equatable {
        let who: String
        let day: String
        let tags: [String]
        let photoId: String?
        let reactions: [Reaction]
    }

    struct Result: Codable, Equatable {
        /// 0-based; the one equal to `weeks` is the final result.
        let week: Int
        let final: Bool
        let winners: [String]
        let losers: [String]
        let team: Bool
        let settled: [String]
    }

    let id: String
    let host: String
    let title: String
    let emoji: String
    let mode: Mode
    let weeks: Int
    /// The first Monday, "2027-01-04".
    let startsOn: String
    let tz: String
    let weeklyStake: String
    let finalStake: String
    let teamWeeks: Int
    let photos: Bool
    let state: State
    let endedAt: String?
    /// This week (0-based) while it runs; nil before it starts and after it ends.
    let week: Int?
    /// Today in the host's time zone.
    let today: String
    let people: [Person]
    let checks: [Check]
    let results: [Result]
    let keptPhotos: [String]
    let canSeePhotos: PhotoAccess
    let nudgesLeft: Int
    /// B4: it ended before its last week because everyone else left.
    var endedEarly: Bool? = nil

    func person(_ id: String?) -> Person? { people.first { $0.id == id } }
    func status(of id: String?) -> Status? { person(id)?.status }
    var joined: [Person] { people.filter { $0.status == .in } }
    var invited: [Person] { people.filter { $0.status == .invited } }
    var hostName: String { person(host)?.name ?? "A friend" }
    var hasStarted: Bool { today >= startsOn }
    /// Joining and changing goals are open until week 1 ends.
    var stillOpen: Bool { state == .on && today < ChallengeDays.add(startsOn, 7) }

    /// The first day to the last Sunday.
    func covers(_ day: String) -> Bool {
        day >= startsOn && day <= ChallengeDays.add(startsOn, weeks * 7 - 1)
    }

    /// The 7 days of a week, Monday first.
    func days(ofWeek week: Int) -> [String] {
        (0..<7).map { ChallengeDays.add(startsOn, week * 7 + $0) }
    }

    /// The days someone logged in a week.
    func checkedDays(_ person: String, week: Int) -> Set<String> {
        let days = Set(days(ofWeek: week))
        return Set(checks.lazy.filter { $0.who == person && days.contains($0.day) }.map(\.day))
    }

    func check(_ person: String, day: String) -> Check? {
        checks.first { $0.who == person && $0.day == day }
    }

    /// Everyone in it, best first for the week (closest to their goal, then most days).
    /// Never a ranking that shames: the view only shows where each person is.
    func standings(week: Int) -> [Standing] {
        joined.map { person in
            Standing(person: person, done: checkedDays(person.id, week: week).count, paused: person.pausedWeek == week)
        }
        .sorted { a, b in
            if a.paused != b.paused { return !a.paused }
            let ra = mode == .most ? Double(a.done) : min(Double(a.done) / Double(max(a.person.goal, 1)), 1)
            let rb = mode == .most ? Double(b.done) : min(Double(b.done) / Double(max(b.person.goal, 1)), 1)
            if ra != rb { return ra > rb }
            if a.done != b.done { return a.done > b.done }
            return a.person.name.localizedCaseInsensitiveCompare(b.person.name) == .orderedAscending
        }
    }

    struct Standing: Identifiable, Equatable {
        let person: Person
        let done: Int
        let paused: Bool
        var id: String { person.id }
        var hitGoal: Bool { done >= person.goal }
    }

    /// Weeks won so far, per person (team weeks count for everyone).
    func wins(_ person: String) -> Int {
        results.filter { !$0.final && ($0.winners.contains(person) || $0.team) }.count
    }

    var teamWeeksMade: Int { results.filter { !$0.final && $0.team }.count }
    var finalResult: Result? { results.first { $0.final } }

    /// "Week 2 of 6", "Starts Mon, Jan 4", "Done".
    var whenText: String {
        switch state {
        case .done: return "Done"
        case .cancelled: return "Cancelled"
        case .on:
            if let week { return "Week \(week + 1) of \(weeks)" }
            if !hasStarted, let date = ChallengeDays.date(startsOn) {
                return "Starts \(date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()))"
            }
            return "\(weeks) \(weeks == 1 ? "week" : "weeks")"
        }
    }
}

/// What I pick when starting a challenge.
struct ChallengeDraft: Equatable, Identifiable {
    /// Only to show it in a sheet.
    var id = UUID()
    var title = "Gym"
    var emoji = "🏋️"
    var mode = Challenge.Mode.goal
    var weeks = 6
    /// Which Monday it starts: 0 this week's (already going), 1 next Monday, up to 26 ahead.
    var startWeeks = 1
    /// Typed by the host; the fields show a faded example until then.
    var weeklyStake = ""
    var finalStake = ""
    var teamWeeks = 4
    var goal = 3
    /// My own habit that logs it.
    var habitId: String?
    var invite: Set<String> = []

    init() {}

    /// 🔁 Rematch: the same again, with the same people (the ones who are my friends).
    @MainActor
    init(rematch challenge: Challenge, me: String?, store: ItemStore, friends: [String]) {
        title = challenge.title
        emoji = challenge.emoji
        mode = challenge.mode
        weeks = challenge.weeks
        weeklyStake = challenge.weeklyStake
        finalStake = challenge.finalStake
        teamWeeks = max(challenge.teamWeeks, 1)
        let mine = challenge.person(me)
        goal = mine?.goal ?? 3
        habitId = mine?.habit.flatMap { id in store.habits.contains { $0.id == id } ? id : nil }
        invite = Set(challenge.joined.map(\.id).filter { $0 != me && friends.contains($0) })
    }

    static let weekChoices = [2, 4, 6, 8, 12]
    /// The faded examples in the stake fields.
    static let weeklyExample = "Loser buys coffee ☕"
    static let finalExample = "Loser buys dinner somewhere fancy 🍝"
    static let teamExample = "Dinner together 🍝"

    struct Wire: Encodable, Equatable {
        let id: String
        let title: String
        let emoji: String
        let mode: String
        let weeks: Int
        let startsOn: String
        let tz: String
        let weeklyStake: String
        let finalStake: String
        let teamWeeks: Int?
        let goal: Int
        let habit: String
        let invite: [String]
    }

    /// The first Monday: this week's, next week's, or one of the 2 after.
    func startsOn(now: Date, timeZone: TimeZone) -> String {
        Self.monday(startWeeks, now: now, timeZone: timeZone)
    }

    /// The last day, a Sunday.
    func endsOn(now: Date, timeZone: TimeZone) -> String {
        ChallengeDays.add(startsOn(now: now, timeZone: timeZone), weeks * 7 - 1)
    }

    static func monday(_ weeksAhead: Int, now: Date, timeZone: TimeZone) -> String {
        ChallengeDays.add(ChallengeDays.monday(of: ChallengeDays.key(now, timeZone: timeZone)), 7 * weeksAhead)
    }

    /// How far ahead it can start (the server says the same).
    static let maxStartWeeks = 26

    /// The quick picks. This week's only Monday to Wednesday, while most of it is left.
    /// Any other Monday comes from "Pick a date".
    static func startChoices(now: Date, timeZone: TimeZone) -> [Int] {
        let today = ChallengeDays.key(now, timeZone: timeZone)
        let daysIn = ChallengeDays.days(from: ChallengeDays.monday(of: today), to: today)
        return (daysIn <= 2 ? [0] : []) + [1, 2]
    }

    /// A day picked on the calendar → the Monday on or after it, as weeks ahead.
    static func weeksAhead(toStart day: String, now: Date, timeZone: TimeZone) -> Int {
        let thisMonday = ChallengeDays.monday(of: ChallengeDays.key(now, timeZone: timeZone))
        let days = ChallengeDays.days(from: thisMonday, to: day)
        let weeks = Int((Double(days) / 7).rounded(.up))
        return min(max(weeks, startChoices(now: now, timeZone: timeZone).first ?? 1), maxStartWeeks)
    }

    func wire(id: String, now: Date, timeZone: TimeZone) -> Wire {
        Wire(id: id, title: title.trimmingCharacters(in: .whitespacesAndNewlines), emoji: emoji, mode: mode.rawValue,
             weeks: weeks, startsOn: startsOn(now: now, timeZone: timeZone), tz: timeZone.identifier,
             weeklyStake: weeklyStake.trimmingCharacters(in: .whitespacesAndNewlines),
             finalStake: finalStake.trimmingCharacters(in: .whitespacesAndNewlines),
             teamWeeks: mode == .team ? min(teamWeeks, weeks) : nil, goal: goal, habit: habitId ?? "",
             invite: invite.sorted())
    }
}

/// Days as the server writes them ("2027-01-04"), counted on a plain calendar so time
/// zones and daylight saving never move them.
enum ChallengeDays {
    private static let utc: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()

    static func date(_ day: String) -> Date? {
        let parts = day.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return utc.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: 12))
    }

    /// Noon that day on this phone, for logging the habit.
    static func localDate(_ day: String, calendar: Calendar) -> Date? {
        let parts = day.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: 12))
    }

    static func string(_ date: Date) -> String {
        let parts = utc.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    static func add(_ day: String, _ count: Int) -> String {
        guard let date = date(day), let moved = utc.date(byAdding: .day, value: count, to: date) else { return day }
        return string(moved)
    }

    /// Days from one day to another ("2027-01-04" to "2027-01-06" is 2).
    static func days(from start: String, to end: String) -> Int {
        guard let a = date(start), let b = date(end) else { return 0 }
        return utc.dateComponents([.day], from: a, to: b).day ?? 0
    }

    /// Today where the host is.
    static func key(_ now: Date, timeZone: TimeZone) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let parts = calendar.dateComponents([.year, .month, .day], from: now)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    /// The Monday on or before a day.
    static func monday(of day: String) -> String {
        guard let date = date(day) else { return day }
        let weekday = utc.component(.weekday, from: date)  // Sunday 1 … Saturday 7
        return add(day, -((weekday + 5) % 7))
    }

    /// "M", "T", "W" … for a day.
    static func letter(_ day: String) -> String {
        guard let date = date(day) else { return "" }
        return ["S", "M", "T", "W", "T", "F", "S"][utc.component(.weekday, from: date) - 1]
    }
}

/// Which days to send to the server, worked out without the network (tested).
enum ChallengeSync {
    struct Changes: Equatable {
        var log: [String] = []
        var unlog: [String] = []
    }

    /// My habit with this name, if I have one ("gym" finds "Gym").
    static func sameName(_ name: String, in habits: [Habit]) -> Habit? {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return habits.first { $0.deletedAt == nil && $0.name.trimmingCharacters(in: .whitespacesAndNewlines)
            .localizedCaseInsensitiveCompare(name) == .orderedSame }
    }

    /// Other habits with the same name as this one, oldest first.
    static func twins(of habit: Habit, in habits: [Habit]) -> [Habit] {
        habits.filter { $0.id != habit.id && $0.deletedAt == nil
            && $0.name.trimmingCharacters(in: .whitespacesAndNewlines)
                .localizedCaseInsensitiveCompare(habit.name.trimmingCharacters(in: .whitespacesAndNewlines)) == .orderedSame }
            .sorted { $0.createdAt < $1.createdAt }
    }

    /// Days that can still change: last week and this week, from the start up to today.
    /// (Last week closes Monday 9 AM; the server says no after that, which is fine.)
    static func openDays(_ challenge: Challenge, today: String) -> [String] {
        let from = max(challenge.startsOn, ChallengeDays.add(ChallengeDays.monday(of: today), -7))
        let last = min(today, ChallengeDays.add(challenge.startsOn, challenge.weeks * 7 - 1))
        guard from <= last else { return [] }
        var days: [String] = []
        var day = from
        while day <= last {
            days.append(day)
            day = ChallengeDays.add(day, 1)
        }
        return days
    }

    /// Log what the habit has and the challenge doesn't; take back what this phone sent
    /// and the habit no longer has.
    static func changes(_ challenge: Challenge, me: String, habitDays: Set<String>, sent: Set<String>, today: String) -> Changes {
        guard challenge.state == .on, challenge.status(of: me) == .in else { return Changes() }
        let mine = Set(challenge.checks.lazy.filter { $0.who == me }.map(\.day))
        var changes = Changes()
        for day in openDays(challenge, today: today) {
            if habitDays.contains(day), !mine.contains(day) {
                changes.log.append(day)
            } else if !habitDays.contains(day), mine.contains(day), sent.contains(day) {
                changes.unlog.append(day)
            }
        }
        return changes
    }
}
