import ActivityKit
import AppIntents
import Foundation

/// A big card on the lock screen and in the Dynamic Island (a Live Activity): a plan or
/// must-do counting down, or the evening check-in. Built into the app and the WaitLive
/// extension. The app starts them while it's open; the server can start them by push.
/// The server sends these fields as JSON, so keep names and types simple.
struct WaitCardAttributes: ActivityAttributes, Hashable {
    enum Kind: String, Codable, Hashable {
        case plan, todo, evening
    }

    struct ContentState: Codable, Hashable {
        /// "Dentist" / "3 things done today ✨"
        var title: String
        /// "2:00 PM · Smile Dental" / "Still open: laundry"
        var subtitle: String
        /// When it starts, in seconds since 1970. 0 on the evening card.
        var startsAt: Double
        /// The evening card's "Tomorrow" lines.
        var lines: [String]
    }

    /// The item it's about. Empty on the evening card.
    var itemID: String
    var kind: Kind
    /// The theme's color (0xRRGGBB) when it started.
    var accent: Int
}

extension WaitCardAttributes.ContentState {
    var start: Date { Date(timeIntervalSince1970: startsAt) }
}

/// A button on a big card. Runs in the app (iOS wakes it in the background), which
/// does the same thing as that button on a notification.
struct WaitCardButton: LiveActivityIntent {
    static let title: LocalizedStringResource = "Answer a card"
    static let isDiscoverable = false

    @Parameter(title: "Item") var itemID: String
    @Parameter(title: "Action") var action: String

    init() {}

    init(itemID: String, action: String) {
        self.itemID = itemID
        self.action = action
    }

    func perform() async throws -> some IntentResult {
        await WaitCardButtons.handler?(itemID, action)
        return .result()
    }
}

/// Set by the app at launch. Empty in the extension, which never runs the buttons.
enum WaitCardButtons {
    nonisolated(unsafe) static var handler: (@Sendable (_ itemID: String, _ action: String) async -> Void)?

    // Same IDs as the notification buttons (CheckInAction).
    static let onMyWay = "WAIT_ON_MY_WAY"
    static let done = "WAIT_DONE"
    static let tomorrow = "WAIT_TOMORROW"
    /// "Can't go": drops the plan, like "Can't make it" on a notification.
    static let cantGo = "WAIT_DROP"
    static let carry = "WAIT_CARRY"
    /// The evening card: just closes it ("How'd today go?" stays on Home).
    static let notNow = "WAIT_NOT_NOW"
    /// Only on cards: buzz again in 10 minutes.
    static let snooze = "WAIT_CARD_SNOOZE"

    /// A shared plan with other people on my calendar (its item id starts like this):
    /// only On my way / Can't go, since moving it is done in the app (45.1).
    static func isShared(_ itemID: String) -> Bool { itemID.hasPrefix("shared-") }
}
