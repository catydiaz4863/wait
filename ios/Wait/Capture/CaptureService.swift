import Foundation

/// One item as the backend's /v1/capture returns it. Dates and times are in my
/// local time ("2026-12-12", "19:00"); "" means not given. See backend/src/capture.ts.
struct CapturedItem: Codable, Equatable {
    var title: String
    var kind: String
    var importance: String
    var firmness: String
    var precision: String
    var date: String
    var time: String
    var endDate: String
    var endTime: String
    var partOfDay: String
    var waitingOn: String
    var note: String
    var location: String = ""
    var people: [String] = []
    /// About how long a to-do takes, so wait. can find it a slot. 0 = no idea.
    var minutes: Int = 0
    /// How it repeats. Nil from a backend that doesn't know about repeats: leave mine alone.
    var repeats: CapturedRepeats?
    /// When it has to be turned in by ("2026-12-13", "23:59"); "" = no deadline.
    var dueDate: String = ""
    var dueTime: String = ""
    /// "personal", "school" or "work"; "" from a backend that doesn't know (leave mine alone).
    var area: String = ""
    /// Work sessions to book before the due date (0-4).
    var sessions: Int = 0
    /// "Wake me up for this": a wake-up alarm before this morning plan.
    var wakeUp: Bool = false
    /// "Remind Angel to…": the friend it's for. Then it's their to-do, sent to them, not mine.
    var forFriend: String = ""
}

/// "every Tue & Thu" as the backend says it. unit "" = doesn't repeat.
struct CapturedRepeats: Codable, Equatable {
    static let weekdayCodes = ["sun", "mon", "tue", "wed", "thu", "fri", "sat"]
    static let never = CapturedRepeats(every: 1, unit: "", weekdays: [], monthDay: 0, until: "")

    var every: Int
    var unit: String
    var weekdays: [String]
    var monthDay: Int
    var until: String
}

extension CapturedItem {
    private enum CodingKeys: String, CodingKey {
        case title, kind, importance, firmness, precision, date, time, endDate, endTime, partOfDay, waitingOn, note
        case location, people, minutes, repeats
        case dueDate, dueTime, area, sessions, wakeUp, forFriend
    }

    /// location and people are optional, so a backend from before they existed still works.
    /// (Written in an extension so the memberwise init stays.)
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        title = try c.decode(String.self, forKey: .title)
        kind = try c.decode(String.self, forKey: .kind)
        importance = try c.decode(String.self, forKey: .importance)
        firmness = try c.decode(String.self, forKey: .firmness)
        precision = try c.decode(String.self, forKey: .precision)
        date = try c.decode(String.self, forKey: .date)
        time = try c.decode(String.self, forKey: .time)
        endDate = try c.decode(String.self, forKey: .endDate)
        endTime = try c.decode(String.self, forKey: .endTime)
        partOfDay = try c.decode(String.self, forKey: .partOfDay)
        waitingOn = try c.decode(String.self, forKey: .waitingOn)
        note = try c.decode(String.self, forKey: .note)
        location = try c.decodeIfPresent(String.self, forKey: .location) ?? ""
        people = try c.decodeIfPresent([String].self, forKey: .people) ?? []
        minutes = try c.decodeIfPresent(Int.self, forKey: .minutes) ?? 0
        repeats = try c.decodeIfPresent(CapturedRepeats.self, forKey: .repeats)
        dueDate = try c.decodeIfPresent(String.self, forKey: .dueDate) ?? ""
        dueTime = try c.decodeIfPresent(String.self, forKey: .dueTime) ?? ""
        area = try c.decodeIfPresent(String.self, forKey: .area) ?? ""
        sessions = try c.decodeIfPresent(Int.self, forKey: .sessions) ?? 0
        wakeUp = try c.decodeIfPresent(Bool.self, forKey: .wakeUp) ?? false
        forFriend = try c.decodeIfPresent(String.self, forKey: .forFriend) ?? ""
    }
}

/// What one capture did. Everything here is already saved; `undo` puts it back.
struct CaptureResult {
    var created: [Item]
    var changes: [CaptureChange]
    /// One line from wait. about what it did ("Moved brunch to Sunday…").
    var summary: String?
    /// A follow-up from wait., when something couldn't be understood. Usually nil.
    var question: String?
    /// When I asked something ("am I free tonight?"): the answer, from my own list.
    var answer: String? = nil
    /// The items that answer is about, as they are now. Soonest first.
    var answerItems: [Item] = []
    /// Lists this capture started ("Gift ideas for Maya").
    var newLists: [ItemList] = []
    /// Things added to, checked off or taken off my lists.
    var listChanges: [ListChange] = []
    /// Ids of to-dos wait. picked a time for (I didn't say one). See Slotting.
    var pickedTimes: Set<String> = []
    /// For those: a couple of other free times, to switch with one tap.
    var timeOptions: [String: [Date]] = [:]
    /// "Remind me to…" with no when: added with no time yet, and these free times
    /// offered (plus Someday). Nothing is scheduled until I pick or say one.
    var whenChoices: [String: [Date]] = [:]
    /// "When am I free for groceries?": times to pick from (nothing added until I tap one).
    var freeTimes: FreeTimes? = nil
    /// Morning plans I asked to be woken up for ("wake me up for the dentist").
    var wakeUps: Set<String> = []
    /// "Remind Angel to call the landlord": to-dos for friends, sent only when I tap Send.
    /// Never saved on my phone.
    var friendAsks: [FriendAskDraft] = []
    /// Places from my lists for a vague plan ("Try Sunday in Brooklyn?").
    var suggestions: [PlaceSuggestion] = []
    /// New things wait. learned about me ("Maya is your sister").
    var remembered: [Memory] = []
    /// Things it knew that aren't true anymore (as they were before).
    var forgotten: [Memory] = []
    /// Habit days logged or un-logged ("went to the gym").
    var habitChanges: [HabitChange] = []
    /// Habits made or changed ("make reading a habit", "I usually go 6–7").
    var habitEdits: [HabitEdit] = []
    /// Work or school hours added or changed ("my shifts this week are…").
    var scheduleChanges: [ScheduleChange] = []
    /// "Find something new nearby": what to search for, and what the phone found.
    var discover: Discover.Request? = nil
    var nearby: [Discover.Found] = []
    /// Why there are no new places ("Turn on Search places…"), when there aren't.
    var nearbyNote: String? = nil
    /// "Heads up" lines about what was added or moved: overlaps, trips, packed days.
    /// Worked out on the phone after it's applied. See RealityCheck.
    var headsUp: [RealityCheck.Note] = []
    /// Talking it through ("gym or study tonight?"): what's here is only proposed.
    /// Nothing is saved until I tap Add these.
    var proposal = false
    /// Short replies to tap ("Both", "Just study").
    var choices: [String] = []
    /// "🗳 Make it a shared plan": the New plan screen, filled in (34.24).
    var poll: SharedPlanDraft? = nil
    /// The past plans the phone searched for this message, and what it sent (see PastPlans).
    var pastLook: PastLook? = nil
    /// "Like this morning's": each new thing's id → the past plan it was copied from.
    var copiedFrom: [String: Item] = [:]
    /// Linked: links made or taken away ("the cake for Mom's birthday brunch").
    var linkChanges: [LinkChange] = []
    /// "For Mom's birthday brunch?": linked only if I tap Yes.
    var linkAsks: [LinkAsk] = []

    /// Nothing was added or changed (there may still be an answer).
    var isEmpty: Bool {
        created.isEmpty && changes.isEmpty && newLists.isEmpty && listChanges.isEmpty && friendAsks.isEmpty
            && remembered.isEmpty && forgotten.isEmpty && habitChanges.isEmpty
            && scheduleChanges.isEmpty && habitEdits.isEmpty && linkChanges.isEmpty
    }
}

/// An existing item a capture changed: exactly how it was, and how it is now.
struct CaptureChange: Identifiable {
    enum Kind { case edited, rescheduled, completed, dropped }

    var kind: Kind
    var before: Item
    var after: Item

    var id: String { after.id }

    var event: ItemEvent.Kind {
        switch kind {
        case .edited: return .edited
        case .rescheduled: return .rescheduled
        case .completed: return .done
        case .dropped: return .dropped
        }
    }
}

/// Sends what I typed, plus my open items as context, to the backend, which asks
/// Claude what to add or change. See backend/src/capture.ts.
enum CaptureService {
    /// The longest chat message on Free and on the paid tiers, in characters (tiers.ts).
    static let freeCharLimit = 4000
    static let paidCharLimit = 20000
    /// How much I may paste in one message on my plan.
    @MainActor static var charLimit: Int { Membership.shared.hasPlus ? paidCharLimit : freeCharLimit }
    private struct TooLongBody: Decodable { let limit: Int? }

    enum CaptureError: LocalizedError {
        case notConnected
        case budgetReached
        case aiNotConfigured
        /// Free's 20 messages for today are used (tiers.ts).
        case freeLimit
        /// Free's 3 photos a day, or Plus's 30.
        case photoLimit
        /// The evening debrief comes with Plus.
        case plusNeeded
        /// The message is longer than my plan takes (tiers.ts: 4,000 characters on Free).
        case tooLong(limit: Int)
        case failed(String)
        case offline

        static let freeLimitText =
            "That's today's 20 free messages. Add things yourself for now, it's back tomorrow, or get wait. Plus for the full chat."
        static let photoLimitText = "That's all the photos the chat can read today. Send it as text, or try again tomorrow."
        static let budgetText = "That's all the AI help for today. Add it yourself for now, and it's back tomorrow."
        static let plusNeededText = "Talking your day through comes with wait. Plus."
        static let freeTooLongText =
            "That's too long for the chat. Free takes about 650 words at a time, and wait. Plus about 3,000. Send it in parts, or get wait. Plus."
        static func tooLongText(limit: Int) -> String {
            limit <= CaptureService.freeCharLimit ? freeTooLongText
                : "That's too long for the chat: about 3,000 words at a time. Send it in parts."
        }

        /// Lines that get a "See wait. Plus" button under them in the chat.
        @MainActor static func offersPlus(_ text: String) -> Bool {
            // Every limit on Free offers the upgrade (M4).
            [freeLimitText, plusNeededText, photoLimitText, freeTooLongText, budgetText].contains(text)
                && !Membership.shared.hasPlus
        }

        var errorDescription: String? {
            switch self {
            case .notConnected: return "Can't reach wait. right now. Try again in a bit, or add it yourself."
            case .budgetReached: return CaptureError.budgetText
            case .aiNotConfigured: return "AI chat isn't working right now. Add it yourself for now."
            case .freeLimit: return CaptureError.freeLimitText
            case .photoLimit: return CaptureError.photoLimitText
            case .plusNeeded: return CaptureError.plusNeededText
            case .tooLong(let limit): return CaptureError.tooLongText(limit: limit)
            // The reason stays out of sight: it's for us, not the person.
            case .failed: return "Couldn't sort that out right now. Try again, or add it yourself."
            case .offline: return "You're offline. Try again once you're back, or add it yourself."
            }
        }
    }

}

extension CaptureService.CaptureError {
    /// No connection at all reads as offline; anything else (timed out, can't connect) as
    /// "can't reach wait.". Never the iPhone's own wording.
    static func from(_ error: URLError) -> Self {
        switch error.code {
        case .notConnectedToInternet, .networkConnectionLost, .dataNotAllowed, .internationalRoamingOff:
            return .offline
        default:
            return .notConnected
        }
    }
}

extension CaptureService {
    /// What Claude decided. Nothing is saved yet; see `CaptureMapper.result`.
    struct Plan {
        var actions: [CaptureAction]
        var summary: String
        var question: String
        var answer: String = ""
        var answerRefs: [String] = []
        var listActions: [ListAction] = []
        var suggestions: [SuggestionWire] = []
        var remember: [RememberWire] = []
        var forget: [String] = []
        var habitChecks: [HabitCheckWire] = []
        var habitActions: [HabitActionWire] = []
        var scheduleActions: [ScheduleActionWire] = []
        var findTime: FindTimeWire? = nil
        var discover: DiscoverWire? = nil
        /// Talking it through: the actions are only a proposal (see CaptureResult.proposal).
        var thinking = false
        /// Short replies to tap while talking it through ("Both", "Just study").
        var choices: [String] = []
        /// A group plan with things still open, offered as a shared plan (34.24).
        var poll: PollWire? = nil
        /// Linked: what to link, unlink or ask about ("link a1 a0").
        var linkActions: [LinkActionWire] = []
    }

    /// "Posada", with the days and times to vote on.
    struct PollWire: Decodable, Equatable {
        struct Question: Decodable, Equatable {
            let kind: String
            let text: String
            let options: [SharedPlan.Option]
        }
        let title: String
        let emoji: String
        let questions: [Question]

        /// The New plan screen, filled in (34.10).
        var draft: SharedPlanDraft? {
            var draft = SharedPlanDraft()
            draft.title = title
            if !emoji.isEmpty { draft.emoji = emoji }
            draft.questions = questions.compactMap { question in
                guard let kind = SharedPlan.Kind(rawValue: question.kind), question.options.count >= 2 else { return nil }
                return .init(kind: kind, text: question.text, options: question.options.map { .init(label: $0.label, value: $0.value) })
            }
            draft.inRounds = draft.questions.count > 1
            return draft.questions.isEmpty || title.isEmpty ? nil : draft
        }
    }

    /// "seafood restaurant", for the plan at `action` (-1: none).
    struct DiscoverWire: Decodable, Equatable {
        var query: String
        var action: Int = -1
        var reason: String = ""

        enum CodingKeys: String, CodingKey { case query, action, reason }

        init(query: String, action: Int = -1, reason: String = "") {
            self.query = query
            self.action = action
            self.reason = reason
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            query = try c.decodeIfPresent(String.self, forKey: .query) ?? ""
            action = try c.decodeIfPresent(Int.self, forKey: .action) ?? -1
            reason = try c.decodeIfPresent(String.self, forKey: .reason) ?? ""
        }
    }

    private struct Request: Encodable {
        let text: String
        let now: String
        let timeZone: String
        let items: [ExistingItem]
        let images: [SharedImage]
        let history: [Turn]
        let lists: [ExistingList]
        let memories: [KnownMemory]
        let habits: [KnownHabit]
        let schedules: [KnownSchedule]
        let mode: Mode
        let screen: ScreenWire?
        /// "thinking": this app holds proposals until Add these (older apps don't).
        var features = ["thinking"]
        /// My friends' names, so "kat" means Cat.
        var friends: [String] = []
        /// Past plans the phone matched for this message (see PastPlans). Nil: it didn't look.
        var past: [ExistingItem]? = nil
        /// 🎬 A video I saved, as the phone read it (never the video itself).
        var video: SharedVideo? = nil
        /// Linked: pairs I said No to linking ("i3 i5"), so they're never asked about again.
        var declinedLinks: [String]? = nil
    }

    /// 🎬 A saved video, read on the phone: its length, what's said (written down by
    /// /v1/transcribe) and the words on screen (read from its frames). See VideoReader.
    struct SharedVideo: Codable, Equatable {
        let seconds: Double
        let said: String
        let onScreen: String
    }

    /// Where the chat was opened: "list" with the list's ref, "habits", "calendar"…
    struct ScreenWire: Encodable, Equatable {
        let kind: String
        let list: String?
        /// A thing on that list that was open (61): "it" means that.
        var entry: String? = nil
        /// 62.4: that thing's recipe, so "in English" or "double it" can change it.
        var ingredients: [String]? = nil
        var steps: [String]? = nil
    }

    /// chat: the usual. debrief: the evening "tell me about your day", where wait.
    /// completes what I did, logs habits and learns what I like.
    enum Mode: String, Encodable {
        case chat, debrief
    }

    /// One earlier exchange in this chat, so replies like "the work one" make sense.
    struct Turn: Encodable, Equatable {
        let said: String
        let replied: String
    }

    private struct SharedImage: Encodable {
        let mediaType = "image/jpeg"
        let data: String
    }

    private struct Response: Decodable {
        let actions: [CaptureAction]
        let summary: String
        let question: String
        let answer: String?
        let answerRefs: [String]?
        let listActions: [ListAction]?
        let suggestions: [SuggestionWire]?
        let remember: [RememberWire]?
        let forget: [String]?
        let habitChecks: [HabitCheckWire]?
        let habitActions: [HabitActionWire]?
        let scheduleActions: [ScheduleActionWire]?
        let findTime: FindTimeWire?
        let discover: DiscoverWire?
        let thinking: Bool?
        let choices: [String]?
        let poll: PollWire?
        let linkActions: [LinkActionWire]?
    }

    private struct ErrorBody: Decodable {
        let error: String
    }

    /// `context`: my open items, keyed by the short ref Claude sees ("i3").
    @MainActor
    /// `images`: JPEGs I shared (flyers, screenshots), already shrunk; see CaptureImage.
    static func plan(
        _ text: String, images: [Data] = [], history: [Turn] = [], context: [String: Item],
        lists: ListContext = ListContext(), memories: MemoryContext = MemoryContext(),
        habits: HabitContext = HabitContext(), schedules: ScheduleContext = ScheduleContext(),
        mode: Mode = .chat, screen: ChatScreen = .home, friends: [String] = [], past: PastLook? = nil,
        video: SharedVideo? = nil, links: [ThingLink] = [], declinedLinks: Set<String> = [], now: Date = Date()
    ) async throws -> Plan {
        guard let config = SyncService.shared.config else { throw CaptureError.notConnected }

        let local = ISO8601DateFormatter()
        local.timeZone = .current
        local.formatOptions = [.withInternetDateTime]  // 2026-12-05T14:03:00-05:00

        // Linked: what's linked to each item, by the refs Claude sees.
        let linkRefs = LinkRefs(context: context, lists: lists, habits: habits)
        let existing = context
            .sorted { (Int($0.key.dropFirst()) ?? 0) < (Int($1.key.dropFirst()) ?? 0) }
            .map { pair -> ExistingItem in
                var described = ExistingItem(ref: pair.key, item: pair.value, calendar: .current)
                described.linked = linkRefs.linked(to: pair.value, links: links)
                return described
            }
        let declined = linkRefs.declined(declinedLinks)

        var request = URLRequest(url: config.baseURL.appendingPathComponent("v1/capture"))
        request.httpMethod = "POST"
        // A long paste (a syllabus, a schedule) can turn into many items, which takes the AI longer to write.
        request.timeoutInterval = video != nil ? 150 : !images.isEmpty ? 90 : text.count > 2000 ? 150 : 60
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(config.token)", forHTTPHeaderField: "Authorization")
        // The owner viewing the app as another plan: the chat's limits follow it too.
        if let plan = Membership.shared.previewing { request.setValue(plan.rawValue, forHTTPHeaderField: "X-Wait-View-As") }
        // The server keeps working on it if I leave the app; this is how it's asked for later.
        let replyId = UUID().uuidString
        request.setValue(replyId, forHTTPHeaderField: "X-Wait-Reply-Id")
        request.httpBody = try JSONEncoder().encode(
            Request(
                text: text, now: local.string(from: now), timeZone: TimeZone.current.identifier, items: existing,
                images: images.map { SharedImage(data: $0.base64EncodedString()) },
                history: history, lists: lists.wire, memories: memories.wire, habits: habits.wire,
                schedules: schedules.wire, mode: mode,
                screen: screen.wire(lists: lists),
                features: SharedPlans.shared.isAvailable ? ["thinking", "polls"] : ["thinking"], friends: friends,
                past: past.map { look in
                    look.sent.sorted { (Int($0.key.dropFirst()) ?? 0) < (Int($1.key.dropFirst()) ?? 0) }
                        .map { ExistingItem(ref: $0.key, item: $0.value, calendar: .current, status: PastPlans.status($0.value)) }
                }, video: video, declinedLinks: declined.isEmpty ? nil : declined))

        // A chat message: what its refs stood for stays on the phone until the reply is
        // in, so it can still be applied if the app is closed meanwhile (ReplyWatch).
        let snapshot = mode == .chat && images.isEmpty && video == nil
            ? ReplySnapshot(
                id: replyId, said: text, sentAt: now, items: ReplySnapshot.ids(context),
                past: past.map { ReplySnapshot.ids($0.sent) } ?? [:], pastSearched: past?.searched ?? 0,
                lists: ReplySnapshot.ids(lists.lists), entries: ReplySnapshot.ids(lists.entries),
                memories: ReplySnapshot.ids(memories.memories), habits: ReplySnapshot.ids(habits.habits),
                schedules: ReplySnapshot.ids(schedules.schedules))
            : nil
        let (code, data) = try await ReplyWatch.shared.send(request, id: replyId, config: config, snapshot: snapshot)
        return try decodePlan(code: code, data: data)
    }

    /// The reply to a message sent before the app was closed, from the server (ReplyWatch).
    @MainActor
    static func resumed(_ snapshot: ReplySnapshot) async throws -> Plan {
        guard let config = SyncService.shared.config else { throw CaptureError.notConnected }
        let (code, data) = try await ReplyWatch.shared.resume(snapshot, config: config)
        return try decodePlan(code: code, data: data)
    }

    /// What POST /v1/capture answered (or the saved reply: the same thing), as a Plan.
    @MainActor
    static func decodePlan(code: Int, data: Data) throws -> Plan {
        guard code == 200 else {
            let reason = (try? JSONDecoder().decode(ErrorBody.self, from: data))?.error ?? "HTTP \(code)"
            switch reason {
            case "daily_budget_reached": throw CaptureError.budgetReached
            case "free_limit": throw CaptureError.freeLimit
            case "photo_limit": throw CaptureError.photoLimit
            case "plus_needed": throw CaptureError.plusNeeded
            case "too_long": throw CaptureError.tooLong(limit: (try? JSONDecoder().decode(TooLongBody.self, from: data))?.limit ?? charLimit)
            case "ai_not_configured", "ai_key_invalid": throw CaptureError.aiNotConfigured
            default: throw CaptureError.failed(reason)
            }
        }

        guard let decoded = try? JSONDecoder().decode(Response.self, from: data) else {
            throw CaptureError.failed("unexpected reply")
        }
        return Plan(
            actions: decoded.actions, summary: decoded.summary, question: decoded.question,
            answer: decoded.answer ?? "", answerRefs: decoded.answerRefs ?? [],
            listActions: decoded.listActions ?? [], suggestions: decoded.suggestions ?? [],
            remember: decoded.remember ?? [], forget: decoded.forget ?? [],
            habitChecks: decoded.habitChecks ?? [], habitActions: decoded.habitActions ?? [], scheduleActions: decoded.scheduleActions ?? [],
            findTime: decoded.findTime, discover: decoded.discover,
            thinking: decoded.thinking ?? false, choices: decoded.choices ?? [], poll: decoded.poll,
            linkActions: decoded.linkActions ?? [])
    }
}

/// One thing Claude wants done: create a new item, or update / complete / drop
/// the item with this ref. Carries the item's full (new) state.
struct CaptureAction: Decodable, Equatable {
    enum Kind: String, Decodable { case create, update, complete, drop }

    var type: Kind
    var ref: String
    var item: CapturedItem

    private enum CodingKeys: String, CodingKey { case type, ref }

    init(type: Kind, ref: String = "", item: CapturedItem) {
        self.type = type
        self.ref = ref
        self.item = item
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        type = try container.decode(Kind.self, forKey: .type)
        ref = try container.decodeIfPresent(String.self, forKey: .ref) ?? ""
        item = try CapturedItem(from: decoder)  // the item fields sit next to type and ref
    }
}

/// How one of my items is described to Claude. No notes: those stay on the phone.
struct ExistingItem: Encodable, Equatable {
    var ref: String
    var title: String
    var kind: String
    var importance: String
    var firmness: String
    var status: String
    var precision: String
    var date: String
    var time: String
    var endDate: String
    var endTime: String
    var partOfDay: String
    var waitingOn: String
    var location: String
    var people: [String]
    var repeats: CapturedRepeats
    var dueDate: String
    var dueTime: String
    var area: String
    /// Linked: refs of what's linked to it ("l2", "i5"). Nil: nothing (or nothing Claude sees).
    var linked: [String]? = nil

    /// `status`: for a past plan, what happened to it ("done", "dropped", "passed").
    init(ref: String, item: Item, calendar: Calendar, status: String? = nil) {
        let captured = CaptureMapper.captured(from: item, calendar: calendar)
        self.ref = ref
        title = captured.title
        kind = captured.kind
        importance = captured.importance
        firmness = captured.firmness
        self.status = status ?? (item.status == .waiting ? "waiting" : "open")
        precision = captured.precision
        date = captured.date
        time = captured.time
        endDate = captured.endDate
        endTime = captured.endTime
        partOfDay = captured.partOfDay
        waitingOn = captured.waitingOn
        location = captured.location
        people = captured.people
        repeats = captured.repeats ?? .never
        dueDate = captured.dueDate
        dueTime = captured.dueTime
        area = captured.area.isEmpty ? Item.Area.personal.rawValue : captured.area
    }
}

/// Turns what the backend says into real Items and changes. Pure, unit-tested.
enum CaptureMapper {
    static func item(from captured: CapturedItem, calendar: Calendar) -> Item? {
        guard var item = plainItem(from: captured, calendar: calendar) else { return nil }
        if item.timePrecision != .none, item.startAt != nil {
            item.repeatRule = captured.repeats.flatMap { rule(from: $0, calendar: calendar) }
        }
        return item
    }

    /// The backend's repeat → a rule. Nil when it doesn't repeat.
    static func rule(from repeats: CapturedRepeats, calendar: Calendar) -> RepeatRule? {
        guard let unit = RepeatRule.Unit(rawValue: repeats.unit) else { return nil }
        let weekdays = repeats.weekdays.compactMap { code in
            CapturedRepeats.weekdayCodes.firstIndex(of: code).map { $0 + 1 }
        }
        return RepeatRule(
            every: min(max(repeats.every, 1), 52), unit: unit,
            weekdays: unit == .week && !weekdays.isEmpty ? Array(Set(weekdays)).sorted() : nil,
            monthDay: unit == .month && (1...31).contains(repeats.monthDay) ? repeats.monthDay : nil,
            until: day(repeats.until, calendar: calendar))
    }

    /// A rule → how the backend says it.
    static func captured(_ rule: RepeatRule?, calendar: Calendar) -> CapturedRepeats {
        guard let rule else { return .never }
        return CapturedRepeats(
            every: max(rule.every, 1), unit: rule.unit.rawValue,
            weekdays: (rule.weekdays ?? []).filter { (1...7).contains($0) }.sorted()
                .map { CapturedRepeats.weekdayCodes[$0 - 1] },
            monthDay: rule.monthDay ?? 0,
            until: rule.until.map { dayString($0, calendar: calendar) } ?? "")
    }

    private static func plainItem(from captured: CapturedItem, calendar: Calendar) -> Item? {
        let title = captured.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return nil }

        var item = Item(title: title)
        item.kind = Item.Kind(rawValue: captured.kind) ?? .task
        item.importance = Item.Importance(rawValue: captured.importance) ?? .nice
        item.firmness = item.kind == .plan ? (Item.Firmness(rawValue: captured.firmness) ?? .flexible) : .flexible
        item.status = item.kind == .loop ? .waiting : .open
        item.waitingOn = nonEmpty(captured.waitingOn)
        item.note = nonEmpty(captured.note)
        item.location = nonEmpty(captured.location)
        item.people = cleanPeople(captured.people)
        item.area = area(captured.area)
        if item.kind == .task { item.dueAt = due(captured.dueDate, captured.dueTime, calendar: calendar) }

        guard let day = day(captured.date, calendar: calendar) else {
            item.timePrecision = .none
            return item
        }

        switch captured.precision {
        case "exact":
            guard let start = moment(day, captured.time, calendar: calendar) else {
                item.timePrecision = .day
                item.startAt = day
                return item
            }
            item.timePrecision = .exact
            item.startAt = start
            if var end = moment(day, captured.endTime, calendar: calendar) {
                if end <= start { end = calendar.date(byAdding: .day, value: 1, to: end) ?? end }
                item.endAt = end
            }
        case "partOfDay":
            item.timePrecision = .partOfDay
            item.startAt = day
            item.partOfDay = PartOfDay(rawValue: captured.partOfDay) ?? .evening
        case "range":
            item.timePrecision = .range
            item.startAt = day
            if let end = self.day(captured.endDate, calendar: calendar), end > day {
                item.endAt = end
            } else {
                item.timePrecision = .day
            }
        default:
            item.timePrecision = .day
            item.startAt = day
        }
        return item
    }

    // MARK: Context

    static let maxContext = 80

    /// The items Claude may see and change: open or waiting, not private.
    /// Dated ones first (soonest first), then undated by most recently touched.
    /// Refs are "i1", "i2", … in that order.
    static func context(from items: [Item], calendar: Calendar, now: Date = Date()) -> [String: Item] {
        // Not old things whose day passed and were let go: they'd crowd out what's coming up.
        let eligible = items.filter {
            $0.deletedAt == nil && ($0.status == .open || $0.status == .waiting) && $0.keepPrivate != true
                && !Missed.isLetGo($0, now: now, calendar: calendar)
        }
        let dated = eligible.filter { $0.timePrecision != .none && $0.startAt != nil }
            .sorted { $0.sortDate(in: calendar) < $1.sortDate(in: calendar) }
        let undated = eligible.filter { $0.timePrecision == .none || $0.startAt == nil }
            .sorted { $0.updatedAt > $1.updatedAt }
        let chosen = (dated + undated).prefix(maxContext)
        var out: [String: Item] = [:]
        for (index, item) in chosen.enumerated() { out["i\(index + 1)"] = item }
        return out
    }

    /// The inverse of `item(from:)`: how an item looks in capture terms.
    static func captured(from item: Item, calendar: Calendar) -> CapturedItem {
        var out = CapturedItem(
            title: item.title, kind: item.kind.rawValue, importance: item.importance.rawValue,
            firmness: item.firmness.rawValue, precision: TimePrecision.none.rawValue,
            date: "", time: "", endDate: "", endTime: "", partOfDay: "",
            waitingOn: item.waitingOn ?? "", note: "",
            location: item.location ?? "", people: item.people ?? [],
            repeats: captured(item.repeatRule, calendar: calendar))
        out.area = (item.area ?? .personal).rawValue
        if let due = item.dueAt {
            out.dueDate = dayString(due, calendar: calendar)
            out.dueTime = timeString(due, calendar: calendar)
        }
        guard item.timePrecision != .none, let start = item.startAt else { return out }
        out.precision = item.timePrecision.rawValue
        out.date = dayString(start, calendar: calendar)
        switch item.timePrecision {
        case .exact:
            out.time = timeString(start, calendar: calendar)
            if let end = item.endAt { out.endTime = timeString(end, calendar: calendar) }
        case .partOfDay:
            out.partOfDay = (item.partOfDay ?? .evening).rawValue
        case .range:
            if let end = item.endAt { out.endDate = dayString(end, calendar: calendar) }
        case .day, .none:
            break
        }
        return out
    }

    // MARK: Turning actions into changes

    /// Works out what a capture does, without saving anything. Actions about
    /// refs I don't have, or that change nothing, are skipped.
    static func result(
        of plan: CaptureService.Plan, context: [String: Item], lists: ListContext = ListContext(),
        existingLists: [ItemList] = [], schedule: [Item]? = nil, hours: Slotting.Window = Slotting.day,
        memories: MemoryContext = MemoryContext(), learns: Bool = true, habits: HabitContext = HabitContext(),
        schedules: ScheduleContext = ScheduleContext(), said: String? = nil, links: [ThingLink] = [],
        now: Date, calendar: Calendar
    ) -> CaptureResult {
        var created: [Item] = []
        var changes: [CaptureChange] = []
        var touched = Set<String>()
        var minutes: [String: Int] = [:]
        /// Work sessions wanted for each new deadline.
        var sessionCounts: [String: Int] = [:]
        /// Which item each action is about, by the action's index (for suggestions).
        var itemForAction: [Int: String] = [:]
        var wakeUps = Set<String>()
        let timeOptions: [String: [Date]] = [:]
        var friendAsks: [FriendAskDraft] = []

        for (index, action) in plan.actions.enumerated() {
            let friendName = action.item.forFriend.trimmingCharacters(in: .whitespacesAndNewlines)
            if action.type == .create, !friendName.isEmpty {
                if let made = item(from: action.item, calendar: calendar) {
                    friendAsks.append(FriendAskDraft(friendName: friendName, item: made))
                }
                continue
            }
            if action.type == .create {
                if let made = item(from: action.item, calendar: calendar) {
                    created.append(made)
                    minutes[made.id] = action.item.minutes
                    if made.dueAt != nil, action.item.sessions > 0 { sessionCounts[made.id] = action.item.sessions }
                    itemForAction[index] = made.id
                    if action.item.wakeUp, made.kind == .plan, made.timePrecision == .exact { wakeUps.insert(made.id) }
                }
                continue
            }
            if let existing = context[action.ref] {
                itemForAction[index] = existing.id
                // "Wake me up for the dentist" changes nothing else about it.
                if action.item.wakeUp, action.type == .update { wakeUps.insert(existing.id) }
            }
            guard let existing = context[action.ref], !touched.contains(existing.id),
                  let change = change(action, to: existing, now: now, calendar: calendar) else { continue }
            touched.insert(existing.id)
            changes.append(change)
            minutes[existing.id] = action.item.minutes
            // Just got a due date ("the problem set is due friday"): it gets sessions like a new one.
            if existing.dueAt == nil, change.after.dueAt != nil, action.item.sessions > 0 {
                sessionCounts[existing.id] = action.item.sessions
            }
        }

        // To-dos keep the when I said: no date stays in To-dos › Anytime, a day stays a day
        // (top of that day on the calendar). wait. only picks a clock time when I tap
        // "Find me a time" (see ReplyBubble). No date at all: offer a day, one tap.
        let pickedTimes = Set<String>()
        // "Remind me to…" with no when: it matters, so it's a must, and the question asks when.
        let asking = !plan.thinking && said.map(asksToBeReminded) == true
            ? Set(created.filter(needsWhen).map(\.id)) : []
        var whenChoices: [String: [Date]] = [:]
        for index in created.indices where !plan.thinking && needsWhen(created[index]) {
            if asking.contains(created[index].id) { created[index].importance = .must }
            whenChoices[created[index].id] = []
        }
        if let schedule {
            let changedIds = Set(changes.map(\.after.id))
            var around = schedule.filter { !changedIds.contains($0.id) } + changes.map(\.after) + created
            // Deadlines get work sessions in the free time before they're due.
            let deadlines = created + changes.map(\.after)
            for deadline in deadlines where sessionCounts[deadline.id] != nil {
                let booked = Deadlines.sessions(
                    for: deadline, count: sessionCounts[deadline.id] ?? 0,
                    minutes: minutes[deadline.id].flatMap { $0 >= 15 ? $0 : nil } ?? Deadlines.defaultMinutes,
                    among: around, hours: hours, now: now, calendar: calendar)
                created += booked
                around += booked
            }
        }

        // The items an answer is about, with any change this same capture made to them.
        var answerItems: [Item] = []
        for ref in plan.answerRefs {
            guard let item = context[ref], !answerItems.contains(where: { $0.id == item.id }) else { continue }
            answerItems.append(changes.first { $0.after.id == item.id }?.after ?? item)
        }

        let listSide = listChanges(plan.listActions, context: lists, existing: existingLists, now: now)

        var suggestions: [PlaceSuggestion] = []
        for wire in plan.suggestions {
            guard let itemId = itemForAction[wire.action], let entry = lists.entries[wire.entryRef],
                  let list = lists.lists.values.first(where: { $0.id == entry.listId }),
                  !suggestions.contains(where: { $0.itemId == itemId && $0.entry.id == entry.id }) else { continue }
            suggestions.append(PlaceSuggestion(
                itemId: itemId, entry: entry, list: list,
                reason: wire.reason.trimmingCharacters(in: .whitespacesAndNewlines)))
        }

        let linking = Self.linkSide(
            plan.linkActions, itemForAction: itemForAction,
            refs: LinkRefs(context: context, lists: lists, habits: habits),
            items: Array(context.values) + created, links: links, now: now)

        let memorySide = memoryChanges(
            remember: plan.remember, forget: plan.forget, context: memories, learns: learns, now: now)

        // New places to look for; "Go here" works on the plan it's for (or the one plan
        // I asked about).
        var discover: Discover.Request?
        if let wire = plan.discover, let query = nonEmpty(wire.query) {
            let askedAbout = answerItems.filter { $0.kind == .plan }
            discover = Discover.Request(
                query: query, reason: wire.reason.trimmingCharacters(in: .whitespacesAndNewlines),
                itemId: itemForAction[wire.action] ?? (askedAbout.count == 1 ? askedAbout[0].id : nil))
        }

        var out = CaptureResult(
            created: created, changes: changes,
            summary: nonEmpty(plan.summary),
            question: nonEmpty(plan.question) ?? (asking.isEmpty ? nil : askWhenQuestion),
            answer: nonEmpty(plan.answer), answerItems: answerItems,
            newLists: listSide.newLists, listChanges: listSide.changes, pickedTimes: pickedTimes,
            timeOptions: timeOptions, whenChoices: whenChoices, freeTimes: freeTimes(plan.findTime, among: schedule ?? [], hours: hours, now: now, calendar: calendar),
            wakeUps: wakeUps,
            suggestions: suggestions, remembered: memorySide.remembered, forgotten: memorySide.forgotten,
            habitChanges: habitChanges(plan.habitChecks, context: habits, now: now, calendar: calendar),
            habitEdits: habitEdits(plan.habitActions, context: habits, now: now),
            scheduleChanges: scheduleChanges(plan.scheduleActions, context: schedules, now: now, calendar: calendar),
            discover: discover)
        out.friendAsks = friendAsks
        out.poll = plan.poll?.draft
        out.linkChanges = linking.changes
        out.linkAsks = linking.asks
        if plan.thinking {
            thinkingItThrough(&out, choices: plan.choices)
        } else if out.answer != nil || out.question != nil {
            // "Going · Maybe · Just save it" under a poster, "Going to the market" under
            // what's on: taps that answer what it just asked.
            out.choices = Array(plan.choices.prefix(3))
        }
        return out
    }

    /// Talking it through: only the proposed plan and the talk stay. Nothing else
    /// happens until I tap Add these.
    static func thinkingItThrough(_ result: inout CaptureResult, choices: [String]) {
        result.newLists = []
        result.listChanges = []
        result.linkChanges = []
        result.linkAsks = []
        result.remembered = []
        result.forgotten = []
        result.habitChanges = []
        result.habitEdits = []
        result.scheduleChanges = []
        result.suggestions = []
        result.discover = nil
        result.freeTimes = nil
        result.timeOptions = [:]
        result.whenChoices = [:]
        result.wakeUps = []
        result.summary = nil
        result.question = nil
        result.choices = Array(choices.prefix(3))
        result.proposal = !result.created.isEmpty || !result.changes.isEmpty
    }

    /// One update / complete / drop applied to an item I already have.
    static func change(_ action: CaptureAction, to existing: Item, now: Date, calendar: Calendar) -> CaptureChange? {
        var after = existing
        switch action.type {
        case .create:
            return nil
        case .complete:
            after.status = .done
            after.completedAt = now
            after.nextCheckAt = nil
            after.updatedAt = now
            return CaptureChange(kind: .completed, before: existing, after: after)
        case .drop:
            after.status = .dropped
            // "I stopped going to therapy": dropped without its repeat, so no next one comes.
            if action.item.repeats?.unit == "" { after.repeatRule = nil }
            after.nextCheckAt = nil
            after.updatedAt = now
            return CaptureChange(kind: .dropped, before: existing, after: after)
        case .update:
            guard let fresh = item(from: action.item, calendar: calendar) else { return nil }
            after.title = fresh.title
            after.kind = fresh.kind
            after.importance = fresh.importance
            after.firmness = fresh.firmness
            after.waitingOn = fresh.waitingOn
            after.location = fresh.location ?? existing.location  // an empty answer never wipes my details
            if after.location != existing.location { after.place = nil }  // somewhere else now
            after.people = fresh.people ?? existing.people
            if !action.item.area.isEmpty { after.area = fresh.area }
            if fresh.dueAt != nil { after.dueAt = fresh.dueAt }  // an empty answer never drops my deadline
            after.timePrecision = fresh.timePrecision
            // Times come back to the minute; keep mine if it's the same minute (snoozes have seconds).
            after.startAt = sameMinute(fresh.startAt, existing.startAt) ? existing.startAt : fresh.startAt
            after.endAt = sameMinute(fresh.endAt, existing.endAt) ? existing.endAt : fresh.endAt
            after.partOfDay = fresh.partOfDay
            if action.item.repeats != nil {
                after.repeatRule = fresh.repeatRule
                after.repeatRule?.skips = existing.repeatRule?.skips  // dates I skipped stay off
            } else if after.timePrecision == .none {
                after.repeatRule = nil  // nothing to repeat from
            }
            if let note = fresh.note {  // new details are added; my old notes stay
                after.note = [existing.note, note].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: "\n")
            }
            if after.status == .open && after.kind == .loop { after.status = .waiting }
            if after.status == .waiting && after.kind != .loop { after.status = .open }

            let moved = after.timePrecision != existing.timePrecision || after.startAt != existing.startAt
                || after.endAt != existing.endAt || after.partOfDay != existing.partOfDay
            if moved { after.resurfaceCount = 0 }
            guard after != existing else { return nil }
            after.updatedAt = now
            return CaptureChange(kind: moved ? .rescheduled : .edited, before: existing, after: after)
        }
    }

    /// "2026-12-12" → midnight that day in my calendar.
    static func day(_ text: String, calendar: Calendar) -> Date? {
        let parts = text.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
    }

    /// "2026-12-13" + "23:59" → that moment. With no time, the end of that day.
    static func due(_ date: String, _ time: String, calendar: Calendar) -> Date? {
        guard let day = day(date, calendar: calendar) else { return nil }
        return moment(day, time, calendar: calendar) ?? moment(day, "23:59", calendar: calendar)
    }

    /// "school" → .school; personal (the default) is stored as nil.
    static func area(_ text: String) -> Item.Area? {
        guard let area = Item.Area(rawValue: text), area != .personal else { return nil }
        return area
    }

    /// The day plus "19:30".
    static func moment(_ day: Date, _ time: String, calendar: Calendar) -> Date? {
        let parts = time.split(separator: ":").compactMap { Int($0) }
        guard parts.count == 2, (0..<24).contains(parts[0]), (0..<60).contains(parts[1]) else { return nil }
        return calendar.date(bySettingHour: parts[0], minute: parts[1], second: 0, of: day)
    }

    private static func sameMinute(_ a: Date?, _ b: Date?) -> Bool {
        guard let a, let b else { return a == nil && b == nil }
        return Int(a.timeIntervalSince1970 / 60) == Int(b.timeIntervalSince1970 / 60)
    }

    static func dayString(_ date: Date, calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    static func timeString(_ date: Date, calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", parts.hour ?? 0, parts.minute ?? 0)
    }

    /// Trimmed, without duplicates (any capitalization), nil when there's nobody.
    static func cleanPeople(_ names: [String]) -> [String]? {
        var seen = Set<String>()
        let people = names
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && seen.insert($0.lowercased()).inserted }
        return people.isEmpty ? nil : Array(people.prefix(10))
    }

    private static func nonEmpty(_ text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}

/// Spots text that looks private (health, IDs, banking) before it's sent anywhere.
/// A nudge, not a wall: I decide.
enum SensitiveCheck {
    private static let patterns = [
        #"\b(diagnos\w*|biopsy|lab results|test results|prescription|psychiatrist|therapist|therapy|std|sti|hiv|pregnan\w*|miscarriage)\b"#,
        #"\b(ssn|social security|passport number|password|pin code|routing number|account number|credit card)\b"#,
        #"\b\d{3}-\d{2}-\d{4}\b"#,  // looks like an SSN
    ]

    static func looksSensitive(_ text: String) -> Bool {
        patterns.contains { text.range(of: $0, options: [.regularExpression, .caseInsensitive]) != nil }
    }
}
