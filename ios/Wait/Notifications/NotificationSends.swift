import Foundation
import UserNotifications

/// A button on a notification that has to reach someone else (N3): Yes · Maybe · Can't go,
/// On my way, Next round, Approve. If it doesn't go through, it's tried again a little
/// later. If that fails too, a notification says it didn't send and why, and it goes
/// the next time wait. opens.
@MainActor
enum NotificationSends {
    struct Pending: Codable, Equatable {
        enum Kind: String, Codable {
            /// A button on one of my items (an invite's answer, a shared plan's On my way).
            case item
            /// A host's button on a shared plan's notification (Next round, Approve).
            case plan
        }
        let kind: Kind
        let action: String
        /// The item's id, or the shared plan's.
        let id: String
        /// For Approve: who it's about.
        var who: String?
    }

    /// Couldn't find what the button is about: likely offline, so nothing loaded.
    struct NotFound: Error {}

    /// The second try: still inside the time iOS gives a notification button.
    static var retryAfter: Duration = .seconds(8)
    private static let pendingKey = "notificationSends.pending"
    private static let noticePrefix = "wait.unsent."

    /// Tries now, then once more. Returns whether it went through.
    @discardableResult
    static func send(_ pending: Pending) async -> Bool {
        do {
            try await perform(pending)
            return true
        } catch {
            try? await Task.sleep(for: retryAfter)
            do {
                try await perform(pending)
                return true
            } catch {
                keep(pending)
                tellUnsent(pending, error: error)
                return false
            }
        }
    }

    /// When wait. opens: anything that didn't go through goes now.
    static func retryPending() async {
        let waiting = saved
        guard !waiting.isEmpty else { return }
        var left: [Pending] = []
        for pending in waiting {
            do {
                try await perform(pending)
                UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: [noticeId(pending)])
            } catch {
                left.append(pending)
            }
        }
        save(left)
    }

    // MARK: - Doing it

    private static func perform(_ pending: Pending) async throws {
        switch pending.kind {
        case .item: try await performItem(pending)
        case .plan: try await performPlan(pending)
        }
    }

    private static func performItem(_ pending: Pending) async throws {
        if let answer = CheckInAction(rawValue: pending.action)?.rsvp {
            guard let source = RsvpNotes.source(forItem: pending.id) else { return }  // not an invite anymore
            try await RsvpCard.send(answer, to: source)
            return
        }
        let plans = SharedPlans.shared
        if plans.plan(forItem: pending.id) == nil { await plans.load() }
        guard let plan = plans.plan(forItem: pending.id) else { throw NotFound() }
        if pending.action == CheckInAction.onMyWay.rawValue {
            try await plans.onMyWay(plan)
        } else {
            try await plans.rsvp(plan, .no)
        }
        await plans.load()
    }

    private static func performPlan(_ pending: Pending) async throws {
        let plans = SharedPlans.shared
        await plans.load()
        guard let plan = plans.plan(pending.id), let action = PlanAction(rawValue: pending.action) else { throw NotFound() }
        switch action {
        case .automatic: try await plans.setAdvance(plan, .auto)
        case .nextRound: try await plans.nextRound(plan)
        case .approve:
            guard let who = pending.who, let person = plan.person(who) else { return }
            try await plans.approveAddress(for: person, in: plan)
        }
    }

    // MARK: - Telling me

    /// "Couldn't send Can't go · No internet right now. It goes when you open wait."
    private static func tellUnsent(_ pending: Pending, error: Error) {
        let content = UNMutableNotificationContent()
        content.title = "Couldn't send \(label(pending.action))"
        content.body = "\(reason(error)) It'll go the next time you open wait. Tap to try now."
        content.sound = nil
        content.userInfo = ["source": "unsent"]
        let request = UNNotificationRequest(identifier: noticeId(pending), content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }

    static func label(_ action: String) -> String {
        switch action {
        case CheckInAction.rsvpYes.rawValue: return "your Yes"
        case CheckInAction.rsvpMaybe.rawValue: return "your Maybe"
        case CheckInAction.rsvpNo.rawValue, CheckInAction.drop.rawValue: return "your Can't go"
        case CheckInAction.onMyWay.rawValue: return "On my way"
        case PlanAction.automatic.rawValue: return "Automatic"
        case PlanAction.nextRound.rawValue: return "Next round"
        case PlanAction.approve.rawValue: return "the address"
        default: return "your answer"
        }
    }

    /// Why, in plain words.
    static func reason(_ error: Error) -> String {
        if let url = error as? URLError,
           [.notConnectedToInternet, .networkConnectionLost, .timedOut, .cannotConnectToHost, .dataNotAllowed]
            .contains(url.code) {
            return "No internet right now."
        }
        return "wait. couldn't reach its server."
    }

    private static func noticeId(_ pending: Pending) -> String {
        noticePrefix + pending.kind.rawValue + "." + pending.id + (pending.who.map { ".\($0)" } ?? "")
    }

    // MARK: - Saved

    private static var saved: [Pending] {
        guard let data = UserDefaults.standard.data(forKey: pendingKey) else { return [] }
        return (try? JSONDecoder().decode([Pending].self, from: data)) ?? []
    }

    private static func save(_ list: [Pending]) {
        if list.isEmpty {
            UserDefaults.standard.removeObject(forKey: pendingKey)
        } else {
            UserDefaults.standard.set(try? JSONEncoder().encode(list), forKey: pendingKey)
        }
    }

    /// The newest answer for the same thing wins (Yes, then Can't go: only Can't go goes).
    private static func keep(_ pending: Pending) {
        var list = saved.filter { !($0.kind == pending.kind && $0.id == pending.id && $0.who == pending.who) }
        list.append(pending)
        save(Array(list.suffix(20)))
    }

    /// Signing out: nothing of mine goes later.
    static func forget() { save([]) }
}
