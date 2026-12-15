import SwiftUI

/// Settings → Calendars: show the phone's calendars in wait. (read only, never leaves
/// this phone), pick which ones, say which one is your work or classes ("Used as"),
/// and how they work in wait. See Store/CalendarService.swift.
struct CalendarSettingsView: View {
    @Environment(ItemStore.self) private var store
    @State private var phone = CalendarService.shared
    @State private var asking: CalendarMirror.Info?

    var body: some View {
        Form {
            Section {
                if phone.isDenied {
                    Button {
                        phone.openSettings()
                    } label: {
                        Label("Turn calendar access back on", systemImage: "gear")
                    }
                } else if !phone.hasAccess {
                    Button {
                        Task { await phone.connect() }
                    } label: {
                        Label("Connect my calendar", systemImage: "calendar.badge.plus")
                    }
                } else {
                    Toggle("📅 Show my calendar in wait.", isOn: binding(\.on))
                }
            } footer: {
                Text(phone.isDenied
                     ? "wait. isn't allowed to see your calendar. Tap above, then Calendars → Full Access."
                     : "Read only: wait. never changes or deletes your events. They stay on this phone and aren't copied to wait.'s servers.")
            }

            if phone.hasAccess && phone.prefs.on {
                Section {
                    ForEach(phone.calendars) { info in
                        calendarRow(info)
                    }
                } header: {
                    Text("Which calendars")
                } footer: {
                    Text("All-day events (vacation, holidays) sit at the top of the day and never count as busy.")
                }

                Section("How they work in wait.") {
                    Toggle(isOn: binding(\.countsBusy)) {
                        labeled("Count as busy", "Ideas and free times go around them")
                    }
                    Toggle(isOn: binding(\.remindsToo)) {
                        labeled("wait. reminders too", "Only for events with no alert of their own, so nothing doubles")
                    }
                    Toggle(isOn: binding(\.chatSees)) {
                        labeled("Chat can see them", "Only titles and times, only when you ask")
                    }
                }
            }

            Section {
                DisclosureGroup("Using Google or Outlook?") {
                    Text("Add the account to your iPhone once, and wait. sees it too:\n1. iPhone Settings → Apps → Calendar\n2. Calendar Accounts → Add Account\n3. Pick Google or Outlook and turn on Calendars")
                        .font(.footnote)
                        .foregroundStyle(Theme.secondaryText)
                        .padding(.vertical, 4)
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .navigationTitle("Calendars")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { phone.refresh() }
        .confirmationDialog(asking.map { "Is “\($0.title)” your work or classes?" } ?? "",
                            isPresented: Binding(get: { asking != nil }, set: { if !$0 { asking = nil } }),
                            titleVisibility: .visible, presenting: asking) { info in
            ForEach(store.schedules) { schedule in
                Button((schedule.area == .school ? "🎓 My " : "💼 My ") + schedule.name + " hours") {
                    link(info, to: schedule)
                }
            }
            Button("＋ A new job") { link(info, to: newSchedule(info, area: .work)) }
            Button("＋ My classes") { link(info, to: newSchedule(info, area: .school)) }
            Button("No, just show the events") { unlink(info) }
        } message: { _ in
            Text("Then wait. treats these events as those hours: no typing your shifts twice.")
        }
    }

    // MARK: - Pieces

    private func calendarRow(_ info: CalendarMirror.Info) -> some View {
        let shown = CalendarMirror.isShown(info, prefs: phone.prefs)
        return VStack(alignment: .leading, spacing: 6) {
            Toggle(isOn: Binding(get: { shown }, set: { show($0, info) })) {
                HStack(spacing: 10) {
                    Circle().fill(Color(hex: info.color)).frame(width: 12, height: 12)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(info.title)
                        if !info.source.isEmpty {
                            Text(info.source)
                                .font(.caption)
                                .foregroundStyle(Theme.secondaryText)
                        }
                    }
                }
            }
            if shown && info.kind == .normal {
                Button {
                    asking = info
                } label: {
                    HStack(spacing: 4) {
                        Text("Used as")
                            .foregroundStyle(Theme.secondaryText)
                        Text(usedAs(info))
                            .foregroundStyle(phone.prefs.usedAs[info.id] == nil ? Theme.secondaryText : Theme.primary)
                            .fontWeight(.semibold)
                        Image(systemName: "chevron.right")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(Theme.secondaryText)
                    }
                    .font(.subheadline)
                    .padding(.leading, 22)
                }
                .buttonStyle(.borderless)
            }
        }
    }

    private func labeled(_ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
            Text(detail)
                .font(.caption)
                .foregroundStyle(Theme.secondaryText)
        }
    }

    /// "💼 Starbucks hours", "Just events"
    private func usedAs(_ info: CalendarMirror.Info) -> String {
        guard let id = phone.prefs.usedAs[info.id], let schedule = store.schedules.first(where: { $0.id == id }) else {
            return "Just events"
        }
        return (schedule.area == .school ? "🎓 " : "💼 ") + schedule.name + " hours"
    }

    private func binding(_ path: WritableKeyPath<CalendarMirror.Prefs, Bool>) -> Binding<Bool> {
        Binding(get: { phone.prefs[keyPath: path] }, set: { phone.prefs[keyPath: path] = $0 })
    }

    private func show(_ on: Bool, _ info: CalendarMirror.Info) {
        if info.kind == .normal {
            if on { phone.prefs.off.remove(info.id) } else { phone.prefs.off.insert(info.id) }
        } else {
            if on { phone.prefs.turnedOn.insert(info.id) } else { phone.prefs.turnedOn.remove(info.id) }
        }
    }

    private func link(_ info: CalendarMirror.Info, to schedule: Schedule) {
        phone.prefs.usedAs[info.id] = schedule.id
        phone.prefs.asked.insert(info.id)
        Haptics.success()
    }

    private func unlink(_ info: CalendarMirror.Info) {
        phone.prefs.usedAs[info.id] = nil
        phone.prefs.asked.insert(info.id)
    }

    private func newSchedule(_ info: CalendarMirror.Info, area: Item.Area) -> Schedule {
        let schedule = Schedule(name: info.title, area: area)
        store.save(schedule)
        return schedule
    }
}
