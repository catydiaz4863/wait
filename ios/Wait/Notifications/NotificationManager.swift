import UIKit
import UserNotifications

/// Action identifiers for the check-in notification.
enum CheckInAction: String {
    case done = "WAIT_DONE"
    case tomorrow = "WAIT_TOMORROW"
    case drop = "WAIT_DROP"
    case note = "WAIT_NOTE"
    case notNow = "WAIT_NOT_NOW"
    case keep = "WAIT_KEEP"
    case carry = "WAIT_CARRY"
    case letGo = "WAIT_LET_GO"
    case snooze = "WAIT_SNOOZE"
    case logIt = "WAIT_LOG_IT"
    case undoLog = "WAIT_UNDO_LOG"
    case talk = "WAIT_TALK"
    case wakeMe = "WAIT_WAKE_ME"
    case noThanks = "WAIT_NO_THANKS"
    case imUp = "WAIT_IM_UP"
    case fiveMore = "WAIT_FIVE_MORE"
    case wakeReply = "WAIT_WAKE_REPLY"
    case missed = "WAIT_MISSED"
    case onMyWay = "WAIT_ON_MY_WAY"
    /// "I'm going" on a maybe plan: it becomes a real plan.
    case going = "WAIT_GOING"
    /// Yes · Maybe · Can't go on a friend's event or an occasion (36.4).
    case rsvpYes = "WAIT_RSVP_YES"
    case rsvpMaybe = "WAIT_RSVP_MAYBE"
    case rsvpNo = "WAIT_RSVP_NO"
    /// "📸 Snap it" / "Not yet" on the next-schedule ask (38.5).
    case snapSchedule = "WAIT_SNAP_SCHEDULE"
    case notYet = "WAIT_NOT_YET"

    /// The answer a button gives, for the RSVP buttons.
    var rsvp: SharedPlan.Rsvp? {
        switch self {
        case .rsvpYes: return .yes
        case .rsvpMaybe: return .maybe
        case .rsvpNo: return .no
        default: return nil
        }
    }

    static func label(for identifier: String) -> String {
        switch identifier {
        case CheckInAction.done.rawValue: return "Done ✓"
        case CheckInAction.tomorrow.rawValue: return "Tomorrow"
        case CheckInAction.drop.rawValue: return "Dropped"
        case CheckInAction.note.rawValue: return "Note"
        case CheckInAction.notNow.rawValue: return "Not now"
        case CheckInAction.keep.rawValue: return "Keep"
        case CheckInAction.snooze.rawValue: return "15 min"
        case UNNotificationDefaultActionIdentifier: return "Opened app"
        case UNNotificationDismissActionIdentifier: return "Dismissed"
        default: return identifier
        }
    }
}

final class NotificationManager: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NotificationManager()
    static let checkInCategory = NotificationCategory.checkIn.rawValue

    private let center = UNUserNotificationCenter.current()

    /// Called from `application(_:didFinishLaunchingWithOptions:)`.
    func configure() {
        center.delegate = self

        // No `.foreground` option: these run in the background without opening the app.
        // No `.authenticationRequired`: they work from the lock screen without unlocking.
        let done = UNNotificationAction(
            identifier: CheckInAction.done.rawValue, title: "Done ✓", options: [])
        let tomorrow = UNNotificationAction(
            identifier: CheckInAction.tomorrow.rawValue, title: "Tomorrow", options: [])
        let drop = UNNotificationAction(
            identifier: CheckInAction.drop.rawValue, title: "Drop it", options: [.destructive])
        let note = UNTextInputNotificationAction(
            identifier: CheckInAction.note.rawValue,
            title: "Add a note",
            options: [],
            textInputButtonTitle: "Save",
            textInputPlaceholder: "Blocked on…")

        let checkIn = Self.category(.checkIn, [done, tomorrow, drop, note])

        // Heads-up before a plan: same action IDs, wording for "before" instead of "after".
        let moveToTomorrow = UNNotificationAction(
            identifier: CheckInAction.tomorrow.rawValue, title: "Move to tomorrow", options: [])
        let cantMakeIt = UNNotificationAction(
            identifier: CheckInAction.drop.rawValue, title: "Can't make it", options: [.destructive])
        // "On my way": answered, so "keep reminding me" stops.
        let reminder = Self.category(.reminder, [Self.action(.onMyWay, "On my way"), moveToTomorrow, cantMakeIt])
        // A plan with others (45.1): no Move to tomorrow; Can't go changes my answer.
        let sharedPlan = Self.category(.sharedPlan, [
            Self.action(.onMyWay, "On my way"), Self.action(.drop, "Can't go", destructive: true),
        ])

        // A to-do at its time.
        let due = Self.category(.due, [done, Self.action(.snooze, "⏰ 15 min"), tomorrow])

        // Spaced check-ins for undated and leftover things.
        let resurface = Self.category(.resurface, [
            done, Self.action(.notNow, "Not now"), drop,
        ])
        let lastCall = Self.category(.lastCall, [
            Self.action(.keep, "Keep it"), Self.action(.drop, "Drop it", destructive: true),
        ])
        let waiting = Self.category(.waiting, [
            Self.action(.done, "Got it ✓"), Self.action(.notNow, "Still waiting"), drop,
        ])
        let money = Self.category(.money, [
            Self.action(.done, "Settled ✓"), Self.action(.notNow, "Not yet"), drop,
        ])
        // Opens the app on the evening debrief (the only button here that does).
        let talk = UNNotificationAction(
            identifier: CheckInAction.talk.rawValue, title: "🎙 Talk about it", options: [.foreground])
        // "Not now" just closes it: "How'd today go?" stays on Home.
        let sweep = Self.category(.sweep, [talk, Self.action(.notNow, "Not now")])
        let maybe = Self.category(.maybe, [Self.action(.going, "I'm going"), Self.action(.drop, "Skip it")])
        let rsvp = Self.category(.rsvp, [
            Self.action(.rsvpYes, "✅ Yes"), Self.action(.rsvpMaybe, "🤔 Maybe"), Self.action(.rsvpNo, "❌ Can't go"),
        ])

        // My places.
        let sweepTalk = Self.category(.sweepTalk, [talk])
        let atHabit = Self.category(.atHabit, [Self.action(.logIt, "Log it ✓")])
        let habitLogged = Self.category(.habitLogged, [Self.action(.undoLog, "Undo")])

        // Wake-ups. "Wake me up" opens the app, so it can ask to set alarms the first time.
        let wakeOffer = Self.category(.wakeOffer, [
            UNNotificationAction(identifier: CheckInAction.wakeMe.rawValue, title: "Wake me up ⏰", options: [.foreground]),
            Self.action(.noThanks, "No thanks"),
        ])
        let wakeTap = Self.category(.wakeTap, [
            Self.action(.imUp, WakeUps.imUp), Self.action(.fiveMore, WakeUps.fiveMore),
        ])
        let wakeType = Self.category(.wakeType, [
            UNTextInputNotificationAction(
                identifier: CheckInAction.wakeReply.rawValue, title: "Reply", options: [],
                textInputButtonTitle: "Send", textInputPlaceholder: "Type your answer…"),
        ])
        let madeIt = Self.category(.madeIt, [
            Self.action(.done, "Made it ✓"), Self.action(.missed, "Missed it"),
        ])

        // Shared plans, for the host (34.22). The server picks the category.
        let auto = UNNotificationAction(identifier: PlanAction.automatic.rawValue, title: "✨ Automatic", options: [])
        let next = UNNotificationAction(identifier: PlanAction.nextRound.rawValue, title: "⏭ Next round", options: [])
        let approve = UNNotificationAction(identifier: PlanAction.approve.rawValue, title: "📍 Approve", options: [])
        let planTip = Self.category(.planTip, [auto, next])
        let planNext = Self.category(.planNext, [next])
        let planAddress = Self.category(.planAddress, [approve])

        // "📸 Got next week's schedule?" Snap it opens the app on the camera.
        let scheduleAsk = Self.category(.scheduleAsk, [
            UNNotificationAction(identifier: CheckInAction.snapSchedule.rawValue, title: "📸 Snap it", options: [.foreground]),
            Self.action(.notYet, "Not yet"),
        ])

        center.setNotificationCategories([
            scheduleAsk, checkIn, reminder, sharedPlan, due, resurface, lastCall, waiting, money, sweep, sweepTalk, atHabit, habitLogged,
            wakeOffer, wakeTap, wakeType, madeIt, maybe, rsvp, planTip, planNext, planAddress,
        ])
    }

    private static func action(_ id: CheckInAction, _ title: String, destructive: Bool = false) -> UNNotificationAction {
        UNNotificationAction(identifier: id.rawValue, title: title, options: destructive ? [.destructive] : [])
    }

    private static func category(_ category: NotificationCategory, _ actions: [UNNotificationAction]) -> UNNotificationCategory {
        // Swiping these away means Later, not ignored (N9): "Did it happen?" and the spaced
        // check-ins come back at the next check-in, and nice-to-haves still go after a while.
        let options: UNNotificationCategoryOptions = laterWhenSwiped.contains(category) ? [.customDismissAction] : []
        return UNNotificationCategory(identifier: category.rawValue, actions: actions, intentIdentifiers: [], options: options)
    }

    /// The kinds where swiping a notification away puts it off (N9).
    static let laterWhenSwiped: Set<NotificationCategory> = [.checkIn, .resurface, .waiting, .money]

    func requestPermission() async -> Bool {
        (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
    }

    func authorizationStatus() async -> UNAuthorizationStatus {
        await center.notificationSettings().authorizationStatus
    }

    func scheduleCheckIn(
        for item: SpikeItem,
        in seconds: TimeInterval,
        completion: (() -> Void)? = nil
    ) {
        let content = UNMutableNotificationContent()
        content.title = item.title
        content.body = "Did it happen?"
        content.sound = .default
        content.categoryIdentifier = Self.checkInCategory
        content.userInfo = ["itemID": item.id.uuidString]

        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(seconds, 1), repeats: false)
        let request = UNNotificationRequest(
            identifier: item.id.uuidString, content: content, trigger: trigger)

        center.add(request) { error in
            if let error {
                print("wait.: failed to schedule notification: \(error)")
            }
            completion?()
        }
    }

    func cancelAll() {
        center.removeAllPendingNotificationRequests()
        center.removeAllDeliveredNotifications()
    }

    // MARK: - UNUserNotificationCenterDelegate

    /// Banners show while the app is open too, except over the very thing they're about (N7).
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        // A friend changed something, sent a request or invited me: show it now.
        if notification.request.content.userInfo["source"] as? String == "friends" {
            Task { @MainActor in await LiveRefresh.now() }
        }
        // "wait. replied" while I'm in the app: no banner over the chat it's about.
        if notification.request.content.userInfo["source"] as? String == "chat" {
            Task { @MainActor in
                await ReplyWatch.shared.replyArrived(within: 0)
                completionHandler(AppRouter.shared.capture != nil ? [] : [.banner, .list, .sound])
            }
            return
        }
        // Already looking at it (that list, plan, challenge or to-do): no banner, just the list.
        let info = notification.request.content.userInfo
        Task { @MainActor in
            completionHandler(Self.isOnScreen(info) ? [.list] : [.banner, .list, .sound])
        }
    }

    /// Whether what a notification is about is open on screen right now (N7).
    @MainActor
    static func isOnScreen(_ info: [AnyHashable: Any]) -> Bool {
        let router = AppRouter.shared
        let ids = ["groupId", "planId", "askId", "itemID"].compactMap { info[$0] as? String }
        var open: [String] = []
        if let list = router.openList { open.append(list.id) }
        if let plan = router.openPlan { open.append(plan.id) }
        if let item = router.openItemId { open.append(item) }
        if let challenge = router.openChallenge { open.append("challenge:" + challenge.id) }
        if case .list(let id) = router.openLink { open.append(id) }
        return ids.contains { open.contains($0) }
    }

    /// Runs when an action is tapped. If the app was closed, iOS launches it
    /// in the background just long enough to run this, then suspends it again.
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        DispatchQueue.main.async {
            let userInfo = response.notification.request.content.userInfo

            // "A new wait. is ready" (AppUpdates): straight to TestFlight.
            if userInfo["opens"] as? String == "testflight" {
                MainActor.assumeIsolated { AppUpdates.shared.openTestFlight() }
                completionHandler()
                return
            }

            // "wait. replied": a chat reply that finished after I left the app (ReplyWatch).
            // A tap opens the chat, where it shows up.
            if userInfo["source"] as? String == "chat" {
                MainActor.assumeIsolated {
                    let router = AppRouter.shared
                    if router.capture == nil, !router.showsDebrief, !router.showsWakeChat, router.schedulePhoto == nil {
                        router.capture = CaptureRequest(start: .reply)
                    }
                    Task { await ReplyWatch.shared.replyArrived(within: 0) }
                }
                completionHandler()
                return
            }

            // "👀 Angel wants to see your work schedule": answered in the app (40.9).
            if response.notification.request.content.categoryIdentifier == "FREE_ASK",
               let from = (userInfo["from"] as? [String: Any])?["id"] as? String {
                MainActor.assumeIsolated {
                    AppRouter.shared.freeAsk = from
                    Task { await Friends.shared.load() }
                }
                completionHandler()
                return
            }

            // A challenge (an invite, a check-in, a nudge, Monday's result): a tap opens it.
            if let group = userInfo["groupId"] as? String, group.hasPrefix("challenge:") {
                let id = String(group.dropFirst("challenge:".count))
                MainActor.assumeIsolated {
                    Task { await Challenges.shared.load() }
                    if response.actionIdentifier == UNNotificationDefaultActionIdentifier {
                        AppRouter.shared.openChallenge = OpenChallenge(id: id)
                    }
                }
                completionHandler()
                return
            }

            // A shared plan: a button runs in the background, a tap opens the plan.
            if let planId = userInfo["planId"] as? String {
                self.handlePlanResponse(response, planId: planId, who: userInfo["who"] as? String, completion: completionHandler)
                return
            }

            // Real items (M2+). Spike notifications carry no "source".
            if userInfo["source"] as? String == "item", let itemID = userInfo["itemID"] as? String {
                self.handleItemResponse(response, itemID: itemID, completion: completionHandler)
                return
            }
            if userInfo["source"] as? String == "visit" {
                self.handleVisitResponse(response, completion: completionHandler)
                return
            }
            if userInfo["source"] as? String == "wakeup" {
                self.handleWakeResponse(response, completion: completionHandler)
                return
            }
            // ⏰ A diary reminder (65.8): the camera, or today's page, for that list.
            if userInfo["source"] as? String == "diary", let listId = userInfo["listId"] as? String {
                MainActor.assumeIsolated { AppRouter.shared.diaryCapture = listId }
                completionHandler()
                return
            }
            if userInfo["source"] as? String == "wrap" {
                let monthly = userInfo["monthly"] as? Bool ?? false
                MainActor.assumeIsolated { AppRouter.shared.wrap = WrapRequest(monthly: monthly) }
                completionHandler()
                return
            }
            if userInfo["source"] as? String == "sweep" {
                self.handleSweepResponse(response, completion: completionHandler)
                return
            }
            // "Wanna talk about your week?" (N4): opens the chat.
            if userInfo["source"] as? String == "comeBack" {
                if response.actionIdentifier == UNNotificationDefaultActionIdentifier {
                    MainActor.assumeIsolated { AppRouter.shared.capture = CaptureRequest(start: .typing) }
                }
                completionHandler()
                return
            }
            // Any other friend's notification (N1): a tap opens what it's about.
            if userInfo["source"] as? String == "friends" {
                if response.actionIdentifier == UNNotificationDefaultActionIdentifier {
                    let groupId = userInfo["groupId"] as? String
                    let askId = userInfo["askId"] as? String
                    let fromId = (userInfo["from"] as? [String: Any])?["id"] as? String
                    MainActor.assumeIsolated {
                        Task { @MainActor in await Self.openFriendPush(groupId: groupId, askId: askId, fromId: fromId) }
                    }
                }
                completionHandler()
                return
            }

            guard
                let idString = userInfo["itemID"] as? String,
                let itemID = UUID(uuidString: idString)
            else {
                completionHandler()
                return
            }

            let note = (response as? UNTextInputNotificationResponse)?.userText
            let appState = Self.describe(UIApplication.shared.applicationState)
            let secondsSinceLaunch = Date().timeIntervalSince(AppDelegate.launchedAt)

            let updated = SpikeStore.shared.handle(
                actionID: response.actionIdentifier,
                itemID: itemID,
                note: note,
                appState: appState,
                secondsSinceLaunch: secondsSinceLaunch)

            // "Tomorrow" reschedules from the background (1 minute in the spike),
            // proving we can schedule new notifications without opening the app.
            if response.actionIdentifier == CheckInAction.tomorrow.rawValue, let updated {
                self.scheduleCheckIn(for: updated, in: SpikeStore.tomorrowDelay) {
                    DispatchQueue.main.async { completionHandler() }
                }
            } else {
                completionHandler()
            }
        }
    }

    /// The buttons on shared plan notifications (34.22), or a tap that opens the plan.
    private func handlePlanResponse(
        _ response: UNNotificationResponse, planId: String, who: String?, completion: @escaping () -> Void
    ) {
        MainActor.assumeIsolated {
            let action = PlanAction(rawValue: response.actionIdentifier)
            guard let action else {
                if response.actionIdentifier == UNNotificationDefaultActionIdentifier {
                    AppRouter.shared.openPlan = OpenPlan(id: planId)
                }
                completion()
                return
            }
            Task { @MainActor in
                // Tried twice; if it still doesn't go, a notification says so (N3).
                await NotificationSends.send(.init(kind: .plan, action: action.rawValue, id: planId, who: who))
                completion()
            }
        }
    }

    /// Applies a button tapped on a real item's notification, then re-plans notifications.
    /// Usually runs in the background with the app never opening.
    private func handleItemResponse(
        _ response: UNNotificationResponse,
        itemID: String,
        completion: @escaping () -> Void
    ) {
        let note = (response as? UNTextInputNotificationResponse)?.userText
        apply(action: response.actionIdentifier, itemID: itemID, note: note, completion: completion)
    }

    /// A button on a notification or a big card, for one item. Then re-plans notifications.
    func apply(action: String, itemID: String, note: String? = nil, completion: (() -> Void)? = nil) {
        let store = ItemStore.shared
        // Yes · Maybe · Can't go: the answer goes to the host (and nobody's there to ask,
        // so Can't go follows my setting, "Ask every time" keeping it).
        if CheckInAction(rawValue: action)?.rsvp != nil {
            Task { @MainActor in
                await NotificationSends.send(.init(kind: .item, action: action, id: itemID))
                NotificationScheduler.shared.reschedule(items: store.items) { completion?() }
            }
            return
        }
        // A work or school shift (38.4) or the next-schedule ask (38.5): not items.
        if itemID.hasPrefix(WorkDay.shiftPrefix) || itemID.hasPrefix(WorkReminders.askPrefix) {
            Task { @MainActor in
                Self.applyToSchedule(action: action, id: itemID, store: store)
                NotificationScheduler.shared.reschedule(items: store.items) { completion?() }
            }
            return
        }
        store.runMaintenance()
        guard let item = store.items.first(where: { $0.id == itemID }) else {
            completion?()
            return
        }
        // A plan with others (45): On my way tells the others going; Can't go is my answer.
        if WaitCardButtons.isShared(item.id),
           action == CheckInAction.onMyWay.rawValue || action == CheckInAction.drop.rawValue {
            if action == CheckInAction.onMyWay.rawValue { KeepRemindingAnswers.answer(item) }
            Task { @MainActor in
                await NotificationSends.send(.init(kind: .item, action: action, id: item.id))
                NotificationScheduler.shared.reschedule(items: store.items) { completion?() }
            }
            return
        }

        switch action {
        case CheckInAction.done.rawValue:
            store.complete(item)
        case CheckInAction.tomorrow.rawValue:
            store.pushToTomorrow(item)
        case CheckInAction.drop.rawValue:
            store.drop(item)
        case CheckInAction.note.rawValue:
            if let note { store.addNote(item, note) }
        case CheckInAction.notNow.rawValue:
            store.notNow(item)
        case CheckInAction.keep.rawValue:
            store.keep(item)
        case CheckInAction.snooze.rawValue:
            store.snooze(item)
        case CheckInAction.missed.rawValue:
            store.missed(item)
        case CheckInAction.onMyWay.rawValue:
            KeepRemindingAnswers.answer(item)
        case CheckInAction.going.rawValue:
            var going = item
            going.firmness = .flexible
            store.update(going)
        case CheckInAction.wakeMe.rawValue:
            // Opens the app: set it with the usual time, and show it so I can change it.
            MainActor.assumeIsolated { AppRouter.shared.wakeSetupItemId = item.id }
            Task { @MainActor in
                await WakeUpCenter.shared.set(for: item)
                NotificationScheduler.shared.reschedule(items: store.items)
            }
        case UNNotificationDefaultActionIdentifier:
            // Tapped the notification itself (N2): the app opens on that plan or to-do.
            MainActor.assumeIsolated { AppRouter.shared.openItemId = item.id }
        case UNNotificationDismissActionIdentifier:
            // Swiped away (N9): Later. Only the kinds in `laterWhenSwiped` send this.
            if item.status == .open || item.status == .waiting { store.notNow(item) }
        default:
            break
        }

        NotificationScheduler.shared.reschedule(items: store.items) {
            completion?()
        }
    }

    /// Opens what a friend's notification is about. What's on the phone first; if it isn't
    /// here yet (it only just arrived), catch up with the server, then look again.
    @MainActor
    private static func openFriendPush(groupId: String?, askId: String?, fromId: String?) async {
        func route() -> PushRoute {
            let store = ItemStore.shared
            return PushRoute.route(
                groupId: groupId, askId: askId, fromId: fromId,
                lists: Set(store.lists.map(\.id)), items: Set(store.items.map(\.id)),
                friends: Set(Friends.shared.friends.map(\.id)))
        }
        var destination = route()
        if destination == .inbox {
            await LiveRefresh.now()
            destination = route()
        }
        AppRouter.shared.open(destination)
    }

    /// Wake me up / No thanks on an early shift; Snap it / Not yet on the ask for my next
    /// schedule. Tapping the notification itself opens My schedule's photo flow for an ask.
    @MainActor
    private static func applyToSchedule(action: String, id: String, store: ItemStore) {
        if id.hasPrefix(WorkReminders.askPrefix) {
            let scheduleId = String(id.dropFirst(WorkReminders.askPrefix.count))
            switch action {
            case CheckInAction.notYet.rawValue: ScheduleNotes.sayNotYet(scheduleId)
            case CheckInAction.snapSchedule.rawValue, UNNotificationDefaultActionIdentifier:
                AppRouter.shared.schedulePhoto = scheduleId
            default: break
            }
            return
        }
        switch action {
        case CheckInAction.wakeMe.rawValue:
            guard let item = WorkDay.standIn(id: id, schedules: store.typedSchedules, now: Date(), calendar: .current)
            else { return }
            AppRouter.shared.wakeSetupItemId = id
            Task { await WakeUpCenter.shared.set(for: item) }
        case CheckInAction.noThanks.rawValue:
            ScheduleNotes.decline(id)
        default:
            break
        }
    }

    /// A check-in answered from the lock screen, or tapped to open the chat.
    private func handleWakeResponse(_ response: UNNotificationResponse, completion: @escaping () -> Void) {
        let answer: String?
        switch response.actionIdentifier {
        case CheckInAction.imUp.rawValue: answer = WakeUps.imUp
        case CheckInAction.fiveMore.rawValue: answer = WakeUps.fiveMore
        case CheckInAction.wakeReply.rawValue: answer = (response as? UNTextInputNotificationResponse)?.userText
        default:
            answer = nil
            MainActor.assumeIsolated { AppRouter.shared.showsWakeChat = true }
        }
        guard let answer else { return completion() }
        Task { @MainActor in
            await WakeUpCenter.shared.reply(answer)
            completion()
        }
    }

    /// "Carry it all" keeps musts and lets the leftover rules handle the rest;
    /// "Let the nice stuff go" drops today's leftover nice-to-haves.
    private func handleSweepResponse(_ response: UNNotificationResponse, completion: @escaping () -> Void) {
        let store = ItemStore.shared
        store.runMaintenance()
        switch response.actionIdentifier {
        case CheckInAction.letGo.rawValue:
            store.letNiceGo()
        case CheckInAction.talk.rawValue, UNNotificationDefaultActionIdentifier:
            // "How'd today go?" → tell it. (Tapping the notification itself too.)
            MainActor.assumeIsolated { AppRouter.shared.showsDebrief = true }
        default:
            break
        }
        NotificationScheduler.shared.reschedule(items: store.items) {
            completion()
        }
    }

    /// "Log it ✓" at one of my places, or "Undo" on one it logged for me.
    private func handleVisitResponse(_ response: UNNotificationResponse, completion: @escaping () -> Void) {
        let store = ItemStore.shared
        let info = response.notification.request.content.userInfo
        guard let habitId = info["habitId"] as? String,
              let habit = store.habits.first(where: { $0.id == habitId }) else { return completion() }
        let day = (info["day"] as? String).flatMap { Habits.date(fromKey: $0, calendar: .current) }
            ?? response.notification.date
        switch response.actionIdentifier {
        case CheckInAction.logIt.rawValue:
            store.setCheck(habit, on: day, checked: true)
        case CheckInAction.undoLog.rawValue:
            store.setCheck(habit, on: day, checked: false)
        default:
            break  // Tapped the notification itself: the app opens.
        }
        completion()
    }

    private static func describe(_ state: UIApplication.State) -> String {
        switch state {
        case .active: return "active"
        case .inactive: return "inactive"
        case .background: return "background"
        @unknown default: return "unknown"
        }
    }
}

/// Buttons on shared plan notifications.
enum PlanAction: String {
    case automatic = "PLAN_AUTOMATIC"
    case nextRound = "PLAN_NEXT_ROUND"
    case approve = "PLAN_APPROVE"
}
