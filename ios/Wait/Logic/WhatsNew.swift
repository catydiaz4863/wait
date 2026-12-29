import Foundation

/// 🎁 What's new (50): a full-screen card the first time the app opens after an update.
/// The notes ship with the app: nothing is sent or tracked. Pure logic, unit-tested.
///
/// To add notes for a new build: put a new `Release` at the top of `all`, with a new id.
/// 2–3 short lines, only things people will see. A build with no new release shows nothing.
enum WhatsNew {
    struct Feature: Equatable, Identifiable {
        let emoji: String
        let title: String
        let detail: String
        /// "Show me": opens that spot.
        var target: Target? = nil
        var id: String { title }
    }

    enum Target: Equatable {
        /// Lists, with ✅ To-dos glowing for a moment.
        case todos
        case calendar
    }

    struct Release: Equatable, Identifiable {
        /// Unique and never reused: the day it shipped is fine ("2026-12-21").
        let id: String
        /// "Dec 21".
        let date: String
        let features: [Feature]
    }

    /// Newest first.
    static let all: [Release] = [
        Release(id: "2026-12-29-build16", date: "Dec 29", features: [
            Feature(emoji: "🔗", title: "Link things together",
                    detail: "Plans, to-dos, lists and habits have a Linked section: tap + Link. Or tell the chat “mom's brunch the 24th, book a table, add the gift list”."),
            Feature(emoji: "🌙", title: "Calmer notifications",
                    detail: "Friends' notifications wait for your quiet hours to end and come as one summary. Turn on a red number on the app icon in Settings → Notifications."),
            Feature(emoji: "✅", title: "Open a friend's to-do from Activity",
                    detail: "Tap a to-do a friend sent you in Activity and it opens right there. Your own profile picture shows everywhere now too."),
        ]),
        Release(id: "2026-12-28-build15", date: "Dec 28", features: [
            Feature(emoji: "🔔", title: "The bell is now Activity",
                    detail: "What's waiting on you comes first, then everything friends did this month. Tap a line to open it."),
            Feature(emoji: "🎬", title: "Videos become instructions",
                    detail: "In the chat, tap the photo button and pick a saved video to get the recipe, workout or plans. Replies keep going if you leave the app."),
            Feature(emoji: "🌱", title: "Habits, your way",
                    detail: "Add notes to a habit, hold and drag to reorder, and a habit done today on Home is filled with your color."),
        ]),
        Release(id: "2026-12-27-build14", date: "Dec 27", features: [
            Feature(emoji: "🪜", title: "Lists your way",
                    detail: "Stages can show, fold or hide their things. Any list can be a grid with pictures, and ••• › Icon picks its icon or emoji."),
            Feature(emoji: "🗓️", title: "The month at a glance",
                    detail: "Each day in Month shows its main thing, like “🍝 Maya”. Hold a day to pick another.",
                    target: .calendar),
            Feature(emoji: "💬", title: "Paste long texts",
                    detail: "The chat takes much longer texts now, with no daily limit during the beta. See what wait. Plus will include in Settings."),
        ]),
        Release(id: "2026-12-26-build13", date: "Dec 26", features: [
            Feature(emoji: "📲", title: "Know when there's a new wait.",
                    detail: "When a newer build is ready, a small card offers Update in TestFlight and shows how to turn on automatic updates."),
        ]),
        Release(id: "2026-12-26", date: "Dec 26", features: [
            Feature(emoji: "🎟️", title: "Locked, flexible or maybe",
                    detail: "Every plan is Locked, Flexible or Maybe, with one tap to change it. Share a poster and pick Going, Maybe or Just save it."),
            Feature(emoji: "💬", title: "The chat remembers past plans",
                    detail: "Ask “where did Diego and I go last month?” or say “another vet visit like this morning's” to copy one."),
            Feature(emoji: "🔁", title: "Repeats and recipes",
                    detail: "Skip or delete just one date of a repeat. A new recipe starts with a picture."),
        ]),
        Release(id: "2026-12-24", date: "Dec 24", features: [
            Feature(emoji: "📸", title: "Pictures and diaries",
                    detail: "Add a photo to anything on a list. New 📸 Diary lists keep each day: try Outfit of the day or Journal."),
            Feature(emoji: "🍳", title: "Recipes and prices",
                    detail: "Recipes with steps you check off, 🛒 what you need sent to Groceries, and 💲 prices with a total."),
            Feature(emoji: "💬", title: "The chat fills your lists",
                    detail: "Say “maya would love this candle, $24” and it lands on Gifts with the price. Replies come faster too."),
        ]),
        Release(id: "2026-12-22", date: "Dec 22", features: [
            Feature(emoji: "✅", title: "To-dos have a home",
                    detail: "They all live in ✅ To-dos, pinned at the top of Lists. No more surprise 9 AM.", target: .todos),
            Feature(emoji: "📋", title: "Lists, made simple",
                    detail: "Make your own fields or 🪜 stages. Shared lists show who added what, everyone's ratings and 💬 comments."),
            Feature(emoji: "💼", title: "Your work hours stay put",
                    detail: "A linked calendar no longer hides the hours you typed, and the filter only shows what you added.",
                    target: .calendar),
        ]),
    ]

    static let seenKey = "whatsNewSeen"

    /// The release to show now: the newest one I haven't seen. Nil when there's nothing new,
    /// or when this is a brand-new start (they get the setup questions instead).
    static func toShow(releases: [Release] = all, seen: Set<String>?) -> Release? {
        guard let seen, let newest = releases.first, !seen.contains(newest.id) else { return nil }
        return newest
    }

    // MARK: - Remembering (on the phone only)

    static func seen(_ defaults: UserDefaults = .standard) -> Set<String>? {
        defaults.stringArray(forKey: seenKey).map(Set.init)
    }

    static func markSeen(_ releases: [Release] = all, _ defaults: UserDefaults = .standard) {
        let ids = (seen(defaults) ?? []).union(releases.map(\.id))
        defaults.set(Array(ids), forKey: seenKey)
    }

    /// A fresh start (not set up yet): today's notes count as seen, so a new person
    /// never gets a list of changes. Someone set up before has no record yet: they get
    /// this update's notes.
    static func startTracking(isSetUp: Bool, _ defaults: UserDefaults = .standard) {
        guard seen(defaults) == nil else { return }
        if isSetUp {
            defaults.set([String](), forKey: seenKey)
        } else {
            markSeen(all, defaults)
        }
    }
}
