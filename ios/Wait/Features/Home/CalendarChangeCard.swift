import SwiftUI

/// Home, when something about my calendar needs a word from me:
/// - wait. can't see the calendar anymore (access turned off in iPhone Settings),
/// - a calendar used as my work or class hours is gone from the phone,
/// - a plan I made from an event: the event changed ("Update?") or was removed ("Keep it?").
/// One at a time, the most important first.
struct CalendarChangeCard: View {
    @Environment(ItemStore.self) private var store
    @State private var phone = CalendarService.shared

    var body: some View {
        if !store.isTesting && phone.prefs.on {
            if phone.isDenied {
                card("📅", "wait. can't see your calendar anymore",
                     "It was turned off in iPhone Settings. Your events don't show here until it's back on.") {
                    pill("Turn it back on", solid: true) { phone.openSettings() }
                    pill("Stop showing it", solid: false) { withAnimation { phone.prefs.on = false } }
                }
            } else if let lost = CalendarMirror.lostSchedules(calendars: phone.calendars, prefs: phone.prefs).first {
                let name = store.schedules.first { $0.id == phone.prefs.usedAs[lost] }?.name ?? "work"
                card("💼", "Your \(name) hours came from a calendar that's gone",
                     "It isn't on your iPhone anymore, so wait. went back to the hours you typed.") {
                    pill("OK", solid: true) { withAnimation { phone.forgetLost() } }
                }
            } else if let change = store.phoneChanges.first {
                changeCard(change)
            }
        }
    }

    @ViewBuilder
    private func changeCard(_ change: CalendarMirror.Change) -> some View {
        switch change {
        case .changed(let link, let event):
            card("📅", "“\(link.title)” changed in your calendar", what(link, event)) {
                pill("Update my plan", solid: true) { withAnimation { phone.update(change, store: store) } }
                pill("Keep mine", solid: false) { withAnimation { phone.keepMine(change) } }
            }
        case .removed(let link):
            card("📅", "“\(link.title)” was removed from your calendar", "Keep it in wait.?") {
                pill("Keep it", solid: false) { withAnimation { phone.keepMine(change) } }
                pill("Remove it", solid: true) { withAnimation { phone.removePlan(change, store: store) } }
            }
        }
    }

    /// "Now Thu 4:00 PM (was 3:00 PM)", "Now called “Dentist cleaning”"
    private func what(_ link: CalendarMirror.Link, _ event: CalendarMirror.Event) -> String {
        var parts: [String] = []
        if event.title != link.title { parts.append("Now called “\(event.title)”.") }
        if abs(event.start.timeIntervalSince(link.start)) >= 60 || abs(event.end.timeIntervalSince(link.end)) >= 60 {
            let style = Date.FormatStyle.dateTime.weekday(.abbreviated).hour().minute()
            parts.append("Now \(event.start.formatted(style)) (was \(link.start.formatted(style))).")
        }
        return parts.joined(separator: " ") + " Your wait. plan didn't change."
    }

    private func card<Buttons: View>(_ emoji: String, _ title: String, _ detail: String,
                                     @ViewBuilder buttons: () -> Buttons) -> some View {
        Section {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top, spacing: 10) {
                    Text(emoji).font(.title2)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(title).font(.body.weight(.semibold))
                        Text(detail)
                            .font(.footnote)
                            .foregroundStyle(Theme.secondaryText)
                    }
                }
                HStack(spacing: 8) { buttons() }
            }
            .padding(.vertical, 6)
            .listRowBackground(Theme.surface)
        }
    }

    private func pill(_ title: String, solid: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity, minHeight: 38)
                .background(solid ? Theme.primary : Theme.primarySoft, in: Capsule())
                .foregroundStyle(solid ? Theme.onPrimary : Theme.primary)
        }
        .buttonStyle(.borderless)
    }
}
