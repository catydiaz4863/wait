import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

@main
struct WaitLiveBundle: WidgetBundle {
    var body: some Widget {
        WaitCardWidget()
        WaitNextWidget()
        WaitTodayWidget()
        WaitAgendaWidget()
        WaitWeekWidget()
    }
}

/// The big cards (see Shared/WaitCard.swift), on the lock screen. The Dynamic Island
/// stays empty; holding it still shows the card. In the car (CarPlay) and on an Apple
/// Watch it's a small tile: what, when, and how long until it starts.
struct WaitCardWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: WaitCardAttributes.self) { context in
            CardFamilyView(attributes: context.attributes, state: context.state, isStale: context.isStale)
                .activityBackgroundTint(Color(red: 0.12, green: 0.08, blue: 0.09).opacity(0.85))
                .activitySystemActionForegroundColor(.white)
                .widgetURL(CardStyle.link(for: context.attributes))
        } dynamicIsland: { context in
            let accent = CardStyle.accent(context.attributes)
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    CardIcon(kind: context.attributes.kind, accent: accent, size: 36)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    StartTime(state: context.state, isStale: context.isStale)
                        .font(.title3.weight(.bold))
                        .foregroundStyle(.white)
                }
                DynamicIslandExpandedRegion(.center) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(context.state.title).font(.headline).lineLimit(1)
                        Text(context.state.subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    CardButtons(attributes: context.attributes, accent: accent, lastCall: context.isStale)
                }
            } compactLeading: {
                // Nothing in the island: the card lives on the lock screen.
                EmptyView()
            } compactTrailing: {
                EmptyView()
            } minimal: {
                EmptyView()
            }
            .widgetURL(CardStyle.link(for: context.attributes))
            .keylineTint(accent)
        }
        .supplementalActivityFamilies([.small])
    }
}

/// The full card on the lock screen; the small tile in the car and on the watch.
struct CardFamilyView: View {
    let attributes: WaitCardAttributes
    let state: WaitCardAttributes.ContentState
    let isStale: Bool
    @Environment(\.activityFamily) private var family

    var body: some View {
        switch family {
        case .small:
            SmallCardView(attributes: attributes, state: state, isStale: isStale)
                .padding(10)
        default:
            CardView(attributes: attributes, state: state, isStale: isStale)
                .padding(16)
        }
    }
}

/// Car and watch: big text you can read at a glance. No buttons: cards can't be tapped
/// in the car (Apple keeps them look-only there), so answering stays on the phone.
struct SmallCardView: View {
    let attributes: WaitCardAttributes
    let state: WaitCardAttributes.ContentState
    let isStale: Bool

    var body: some View {
        let accent = CardStyle.accent(attributes)
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Image(systemName: CardStyle.symbol(attributes.kind))
                    .font(.caption.weight(.bold))
                    .foregroundStyle(accent)
                Text(state.title)
                    .font(.headline)
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Spacer(minLength: 2)
                StartTime(state: state, isStale: isStale)
                    .font(.headline)
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .fixedSize()
            }
            if !state.subtitle.isEmpty {
                Text(state.subtitle)
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.75))
                    .lineLimit(1)
            }
            if attributes.kind != .evening, state.startsAt > 0 {
                Countdown(start: state.start, kind: attributes.kind, accent: accent)
            }
        }
    }
}

/// "Starts in 25 min" / "Starting now": a soft line, so it doesn't look like a button.
struct Countdown: View {
    let start: Date
    let kind: WaitCardAttributes.Kind
    let accent: Color

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "clock")
                .font(.caption.weight(.bold))
                .foregroundStyle(accent)
            if start <= Date() {
                Text(kind == .todo ? "Time to do it" : "Starting now")
            } else {
                Text(kind == .todo ? "Due in" : "Starts in")
                Text(start, style: .relative)
            }
        }
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(.white)
        .lineLimit(1)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 10)
        .frame(height: 30)
        .background(Capsule().fill(accent.opacity(0.25)))
        .accessibilityElement(children: .combine)
    }
}

enum CardStyle {
    static func accent(_ attributes: WaitCardAttributes) -> Color {
        let hex = attributes.accent
        return Color(
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255)
    }

    static func symbol(_ kind: WaitCardAttributes.Kind) -> String {
        switch kind {
        case .plan: return "calendar"
        case .todo: return "checkmark.circle"
        case .evening: return "moon.stars"
        }
    }

    /// The evening card opens "Talk about it"; the others open the app.
    static func link(for attributes: WaitCardAttributes) -> URL? {
        attributes.kind == .evening ? URL(string: "waitplanner://debrief") : URL(string: "waitplanner://open")
    }
}

struct CardIcon: View {
    let kind: WaitCardAttributes.Kind
    let accent: Color
    var size: CGFloat = 40

    var body: some View {
        Image(systemName: CardStyle.symbol(kind))
            .font(.system(size: size * 0.48, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(Circle().fill(accent))
    }
}

/// When it starts ("7:00 PM"), and "Now" once it has. Stays still: no countdown.
struct StartTime: View {
    let state: WaitCardAttributes.ContentState
    let isStale: Bool

    var body: some View {
        if state.startsAt == 0 {
            EmptyView()
        } else if state.start <= Date() {
            Text("Now")
        } else {
            Text(state.start, style: .time)
                .multilineTextAlignment(.trailing)
        }
    }
}

struct CardView: View {
    let attributes: WaitCardAttributes
    let state: WaitCardAttributes.ContentState
    let isStale: Bool

    var body: some View {
        let accent = CardStyle.accent(attributes)
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                CardIcon(kind: attributes.kind, accent: accent)
                VStack(alignment: .leading, spacing: 2) {
                    Text(state.title)
                        .font(.headline)
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Text(state.subtitle)
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.75))
                        .lineLimit(2)
                }
                Spacer(minLength: 4)
                StartTime(state: state, isStale: isStale)
                    .font(.title3.weight(.bold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .fixedSize()
            }
            if !state.lines.isEmpty {
                VStack(alignment: .leading, spacing: 3) {
                    Text("TOMORROW")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.7))
                    ForEach(state.lines.prefix(3), id: \.self) { line in
                        Text(line).font(.subheadline).foregroundStyle(.white).lineLimit(1)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 12).fill(.white.opacity(0.08)))
            }
            CardButtons(attributes: attributes, accent: accent, lastCall: isStale)
        }
    }
}

/// On my way / Snooze / Tomorrow on a plan, Done / Snooze / Tomorrow on a must-do,
/// Talk about it / Not now in the evening. At last call (under 10 minutes to go)
/// Snooze goes away: On my way / Can't go / Tomorrow, or Done / Tomorrow.
/// A plan with others (an occasion) only ever has On my way / Can't go (45.1).
struct CardButtons: View {
    let attributes: WaitCardAttributes
    let accent: Color
    var lastCall = false

    var body: some View {
        HStack(spacing: 8) {
            switch attributes.kind {
            case .plan where WaitCardButtons.isShared(attributes.itemID):
                // 45.1: a plan with others is moved in the app, so just these two.
                button("On my way", WaitCardButtons.onMyWay, solid: true)
                button("Can't go", WaitCardButtons.cantGo)
            case .plan:
                button("On my way", WaitCardButtons.onMyWay, solid: true)
                if lastCall {
                    button("Can't go", WaitCardButtons.cantGo)
                } else {
                    button("Snooze", WaitCardButtons.snooze)
                }
                button("Tomorrow", WaitCardButtons.tomorrow)
            case .todo:
                button("Done ✓", WaitCardButtons.done, solid: true)
                if !lastCall {
                    button("Snooze", WaitCardButtons.snooze)
                }
                button("Tomorrow", WaitCardButtons.tomorrow)
            case .evening:
                Link(destination: URL(string: "waitplanner://debrief")!) {
                    label("🎙 Talk about it", solid: true)
                }
                button("Not now", WaitCardButtons.notNow)
            }
        }
    }

    private func button(_ title: String, _ action: String, solid: Bool = false) -> some View {
        Button(intent: WaitCardButton(itemID: attributes.itemID, action: action)) {
            label(title, solid: solid)
        }
        .buttonStyle(.plain)
    }

    private func label(_ title: String, solid: Bool) -> some View {
        Text(title)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .frame(height: 36)
            .background(Capsule().fill(solid ? accent : .white.opacity(0.14)))
    }
}
