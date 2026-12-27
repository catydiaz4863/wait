import SwiftUI

/// Set when someone finishes the new setup. Only they get the first-visit hints and the
/// Home starter card: people set up before (TestFlight testers) never see them.
enum FreshStart {
    static let key = "freshStart"

    static func begin(_ defaults: UserDefaults = .standard) {
        defaults.set(true, forKey: key)
    }

    static func isOn(_ defaults: UserDefaults = .standard) -> Bool {
        defaults.bool(forKey: key)
    }
}

/// The first time a new person opens a tab: one small card with the one thing worth
/// knowing there. ✕ and it's gone for good. Replaces the old spotlight tour.
struct FirstVisitHint: View {
    enum Place: String, CaseIterable {
        case home, calendar, lists, habits

        var key: String { "firstVisitHint." + rawValue }

        var title: String {
            switch self {
            case .home: "What's next is on top"
            case .calendar: "Your time, at a glance 📅"
            case .lists: "Lists for everything 🛒"
            case .habits: "Habits, by the week 🌱"
            }
        }

        func text(challenges: Bool) -> String {
            switch self {
            case .home:
                "Tap it for Done or Tomorrow. Tap the wait. button to type, or hold it to talk."
            case .calendar:
                "Pinch to fit your whole day. Month shows each day as an emoji: hold a day to pick another."
            case .lists:
                "Groceries pop up when you're at the store. Change a list's icon from ••• › Icon inside it."
            case .habits:
                "No streaks to lose: missing a day never resets anything. Log them from Home with one tap."
                    + (challenges ? " Challenge a friend is at the bottom." : "")
            }
        }
    }

    let place: Place
    /// Habits only: "Challenge a friend" sits at the bottom, for people who can see challenges.
    var mentionsChallenges = false

    @AppStorage(FreshStart.key) private var fresh = false
    @AppStorage private var seen: Bool

    init(_ place: Place, mentionsChallenges: Bool = false) {
        self.place = place
        self.mentionsChallenges = mentionsChallenges
        _seen = AppStorage(wrappedValue: false, place.key)
    }

    var isShown: Bool { fresh && !seen }

    var body: some View {
        if isShown {
            HStack(alignment: .top, spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(place.title)
                        .font(.subheadline.weight(.bold))
                    Text(place.text(challenges: mentionsChallenges))
                        .font(.subheadline)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Button {
                    Haptics.tap()
                    withAnimation { seen = true }
                } label: {
                    Image(systemName: "xmark")
                        .font(.footnote.weight(.bold))
                        .frame(width: 32, height: 32)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Got it")
            }
            .foregroundStyle(Theme.onPrimary)
            .padding(.leading, 14)
            .padding(.trailing, 6)
            .padding(.vertical, 10)
            .background(Theme.primary, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .transition(.opacity)
        }
    }
}

/// Home before a new person has added anything: three things to say, so the first plan
/// is a real one. Gone once there's anything at all.
struct HomeStarterCard: View {
    static let examples: [(emoji: String, text: String)] = [
        ("💬", "dentist friday at 3"),
        ("🛒", "need eggs and milk"),
        ("🏋️", "gym 3 times a week"),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(brand: "Tell wait. one thing on your mind")
                    .font(.headline)
                    .foregroundStyle(Theme.text)
                Text("Messy is fine. Tap one to try it:")
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondaryText)
            }
            ForEach(Self.examples, id: \.text) { example in
                Button {
                    Haptics.tap()
                    AppRouter.shared.capture = CaptureRequest(start: .prefilled(example.text))
                } label: {
                    HStack(spacing: 10) {
                        Text(example.emoji)
                        Text("“\(example.text)”")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Theme.text)
                        Spacer(minLength: 0)
                        Image(systemName: "arrow.up.circle.fill")
                            .foregroundStyle(Theme.primary)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 11)
                    .background(Theme.surfaceSecondary, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.borderless)
            }
        }
        .padding(.vertical, 6)
    }
}
