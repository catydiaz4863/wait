import SwiftUI

/// Tapping an event from the phone's calendar: read only. Make it a wait. plan (to get
/// wait. reminders, share it, drag it around) or open it in the Calendar app.
struct CalendarEventSheet: View {
    @Environment(ItemStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    let item: Item

    private var info: CalendarMirror.Info? { CalendarService.shared.info(of: item) }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 10) {
                            Circle()
                                .fill(Color(hex: info?.color ?? 0x8E8E93))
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
                        if let info {
                            Text("From 📅 \(info.title)" + (info.source.isEmpty ? "" : " (\(info.source))"))
                                .font(.subheadline)
                                .foregroundStyle(Theme.secondaryText)
                        }
                    }
                    .padding(.vertical, 4)
                }
                .listRowBackground(Theme.surface)

                Section {
                    Button {
                        store.add(CalendarMirror.asPlan(item))
                        Haptics.success()
                        dismiss()
                    } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            Label("Make it a wait. plan", systemImage: "sparkles")
                                .font(.body.weight(.semibold))
                            Text("Get wait. reminders, share it with friends, drag it around. The calendar copy hides here so it's not there twice.")
                                .font(.footnote)
                                .foregroundStyle(Theme.secondaryText)
                        }
                    }
                    Button {
                        if let start = item.startAt,
                           let url = URL(string: "calshow:\(start.timeIntervalSinceReferenceDate)") {
                            openURL(url)
                        }
                    } label: {
                        Label("Open in Calendar", systemImage: "calendar")
                    }
                } footer: {
                    Text("wait. only reads your calendar: change or delete this in the Calendar app.")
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
