import Foundation
import Observation

/// Screens something outside the views can ask to open (a notification button).
@MainActor
@Observable
final class AppRouter {
    static let shared = AppRouter()

    /// "🎙 Talk about it" on the evening notification, or the Home card.
    var showsDebrief = false
    /// "I'm up" on a wake-up alarm, or a check-in notification tapped.
    var showsWakeChat = false
    /// "🎁 Your week is wrapped" tapped: the wrap, weekly or monthly.
    var wrap: WrapRequest?
    /// "Wake me up ⏰" on the night-before ask: the wake-up it just set, to adjust.
    var wakeSetupItemId: String?
    /// The chat, opened from the wait. button (see WaitButton).
    var capture: CaptureRequest?
    /// A shared plan, opened from its notification.
    var openPlan: OpenPlan?
    /// A challenge, from its notification.
    var openChallenge: OpenChallenge?
    /// A plan or to-do, from its notification (my own reminder, or one a friend shared or sent).
    var openItemId: String?
    /// A shared list, from a friend's notification ("Maya is heading to the store").
    var openLink: ChatLink?
    /// A friend's page, from "Angel accepted your friend request".
    var openFriend: String?
    /// The inbox, from a notification about something waiting on my answer.
    var showsInbox = false
    /// "📸 Snap it" on the next-schedule ask (38.5): the photo flow for that schedule.
    var schedulePhoto: String?
    /// The floating + tapped on Home or the Calendar (39.4): that tab opens Add.
    var addTap: AddTap?
    /// A tip's "Try it" for See with… (42.5): RootView goes to the Calendar, which opens the picker.
    var seeWithTap: UUID?
    /// "Plan with Angel" on a friend's page (47.1): the sheets close, and the Calendar
    /// opens See with… with that friend picked. Their id.
    var seeWithFriend: String?
    /// "Try it" on What should I do? in Things wait. can do: Home opens it.
    var showsWhatNow = false
    /// "👀 Angel wants to see your work schedule" tapped (40.7): that friend's id, for the answer sheet (40.9).
    var freeAsk: String?
    /// Just became friends (40.6): what they can see of me. That friend's id.
    var freeQuestion: String?
    /// "Show me" on What's new (50.2): Lists opens with ✅ To-dos glowing for a moment.
    var highlightTodos: UUID?
    /// 📸 Today's for a diary list (65.8): its reminder or calendar block was tapped. Its id.
    var diaryCapture: String?
    /// The list on screen, if one is open, so the chat knows "eggs" go on it.
    var openList: OpenList?
    /// A tip's button that goes to another tab: Habits (maybe with Challenge a friend open)
    /// or the Calendar's Month. RootView switches tabs; the tab opens the rest.
    var goTo: GoTo?

    struct GoTo: Equatable {
        enum Place { case habits, newChallenge, month }
        let place: Place
        let id = UUID()
    }

    struct OpenList: Equatable {
        let id: String
        let name: String
    }

    struct AddTap: Equatable {
        enum Screen { case home, calendar }
        let screen: Screen
        /// What the form starts as (a tip can ask for an occasion).
        var kind: AddDraft.Kind? = nil
        let id = UUID()
    }

    nonisolated init() {}

    /// A friend's notification tapped (N1): open what it's about.
    func open(_ route: PushRoute) {
        switch route {
        case .list(let id): openLink = .list(id)
        case .item(let id): openItemId = id
        case .friend(let id): openFriend = id
        case .inbox: showsInbox = true
        }
    }
}
