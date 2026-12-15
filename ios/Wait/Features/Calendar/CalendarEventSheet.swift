import SwiftUI

/// Tapping an event from the phone's calendar: read only. Open it in the Calendar app (the
/// big button: invitees and notes are there), or make it a wait. plan.
struct CalendarEventSheet: View {
    @Environment(ItemStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    let item: Item

    private var phone: CalendarService { CalendarService.shared }
    private var info: CalendarMirror.Info? { phone.info(of: item) }
    private var event: CalendarMirror.Event? { phone.event(of: item) }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 10) {
                            Circle()
                                .fill(Color(hex: info.map { CalendarMirror.color($0, prefs: phone.prefs) } ?? 0x8E8E93))
                                .frame(width: 12, height: 12)
                            Text(item.title)
                                .font(.title2.weight(.bold))
                        }
                        Text(when)
                            .font(.body)
                        if let place = item.location {
                            Text("📍 " + place)
                                .font(.subheadline)
                                .foregroundStyle(Theme.secondaryText)
                        }
                        if let alerts = alertsLine {
                            Text(alerts)
                                .font(.subheadline)
                                .foregroundStyle(Theme.secondaryText)
                        }
                        if let info {
                            Text("📅 " + CalendarMirror.tag(info))
                                .font(.caption.weight(.semibold))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(Color(hex: CalendarMirror.color(info, prefs: phone.prefs)).opacity(0.18),
                                            in: Capsule())
                        }
                    }
                    .padding(.vertical, 4)
                }
                .listRowBackground(Theme.surface)

                Section {
                    Button {
                        if let start = item.startAt,
                           let url = URL(string: "calshow:\(start.timeIntervalSinceReferenceDate)") {
                            openURL(url)
                        }
                    } label: {
                        Label("Open in Calendar", systemImage: "calendar")
                            .font(.body.weight(.semibold))
                            .frame(maxWidth: .infinity, minHeight: 48)
                            .foregroundStyle(Theme.onPrimary)
                            .background(Theme.primary, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                } footer: {
                    Text("👥 Invitees and notes are in your Calendar app. wait. only reads the name, time and place, and never changes anything there.")
                        .padding(.top, 6)
                }

                Section {
                    Button {
                        store.add(CalendarMirror.asPlan(item))
                        Haptics.success()
                        dismiss()
                    } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            Label("Make it a wait. plan", systemImage: "sparkles")
                                .font(.body.weight(.semibold))
                            Text("wait. makes its own copy to share or drag around. Changes in wait. won't change your Calendar app.")
                                .font(.footnote)
                                .foregroundStyle(Theme.secondaryText)
                        }
                    }
                }
                .listRowBackground(Theme.surface)
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle("Calendar event")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    /// "🔔 30 min before · wait. lets you know", "🔔 Your Calendar app lets you know"
    private var alertsLine: String? {
        guard let event, !event.isAllDay else { return nil }
        let byWait = phone.prefs.waitAlerts.contains(event.calendarId)
        let times = event.alertMinutes.filter { $0 >= 0 }.sorted(by: >).map(Self.before)
        let who = byWait ? "wait. lets you know" : "your Calendar app lets you know"
        if times.isEmpty { return byWait ? "🔔 wait. lets you know" : nil }
        return "🔔 " + times.joined(separator: ", ") + " · " + who
    }

    /// "30 min before", "1 hour before", "At the start"
    private static func before(_ minutes: Int) -> String {
        if minutes == 0 { return "At the start" }
        if minutes % 1440 == 0 { return minutes == 1440 ? "1 day before" : "\(minutes / 1440) days before" }
        if minutes % 60 == 0 { return minutes == 60 ? "1 hour before" : "\(minutes / 60) hours before" }
        return "\(minutes) min before"
    }

    /// "Today · 2:00 – 3:00 PM", "Fri, Dec 18 · All day"
    private var when: String {
        guard let start = item.startAt else { return "" }
        let calendar = Calendar.current
        let day = calendar.isDateInToday(start) ? "Today"
            : calendar.isDateInTomorrow(start) ? "Tomorrow"
            : start.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
        guard item.timePrecision == .exact else {
            if let end = item.endAt, item.timePrecision == .range {
                return day + " – " + end.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()) + " · All day"
            }
            return day + " · All day"
        }
        var time = start.formatted(date: .omitted, time: .shortened)
        if let end = item.endAt { time += " – " + end.formatted(date: .omitted, time: .shortened) }
        return day + " · " + time
    }
}
