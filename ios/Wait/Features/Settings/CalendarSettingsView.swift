import SwiftUI

/// Settings → Calendars: show the phone's calendars in wait. (it can see them, never change
/// them), and tap one to pick who lets you know about its events, its color, and whether
/// it's your work or classes. See Store/CalendarService.swift.
struct CalendarSettingsView: View {
    @State private var phone = CalendarService.shared
    @AppStorage(CantGo.key) private var cantGoRaw = CantGo.keep.rawValue
    @AppStorage(MonthLook.key) private var monthLookRaw = MonthLook.emoji.rawValue

    var body: some View {
        Form {
            Section {
                ForEach(MonthLook.allCases) { choice in
                    Button {
                        monthLookRaw = choice.rawValue
                        Haptics.light()
                    } label: {
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(choice.title).font(.body.weight(.semibold)).foregroundStyle(Theme.text)
                                Text(choice.detail).font(.footnote).foregroundStyle(Theme.secondaryText)
                            }
                            Spacer(minLength: 0)
                            if monthLookRaw == choice.rawValue {
                                Image(systemName: "checkmark").font(.body.weight(.bold)).foregroundStyle(Theme.primary)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(monthLookRaw == choice.rawValue ? .isSelected : [])
                }
            } header: {
                Text("Month shows")
            }

            // 36.6: what Can't go (or Didn't go) does to it.
            Section {
                ForEach(CantGo.allCases) { choice in
                    Button {
                        cantGoRaw = choice.rawValue
                        Haptics.light()
                    } label: {
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(choice.title).font(.body.weight(.semibold)).foregroundStyle(Theme.text)
                                Text(choice.detail).font(.footnote).foregroundStyle(Theme.secondaryText)
                            }
                            Spacer(minLength: 0)
                            if cantGoRaw == choice.rawValue {
                                Image(systemName: "checkmark").font(.body.weight(.bold)).foregroundStyle(Theme.primary)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(cantGoRaw == choice.rawValue ? .isSelected : [])
                }
            } header: {
                Text("When I can’t go")
            } footer: {
                Text("Only your calendar changes. The host just sees your answer.")
            }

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
                     : "wait. can see your events so it can plan around them. It can't change or delete anything.")
            }

            if phone.hasAccess && phone.prefs.on {
                Section {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("🔔 Who lets you know?")
                            .font(.body.weight(.semibold))
                        Text(brand: "Your Calendar app alerts you like always. Want wait. to do it instead? Tap a calendar.")
                            .font(.subheadline)
                            .foregroundStyle(Theme.secondaryText)
                    }
                    .padding(.vertical, 2)
                }

                Section {
                    ForEach(phone.calendars) { info in
                        NavigationLink {
                            CalendarDetailView(info: info)
                        } label: {
                            calendarRow(info)
                        }
                    }
                } header: {
                    Text("Your calendars")
                } footer: {
                    Text("Tap one to pick who lets you know, its color, or if it's your work or classes.")
                }

                Section {
                    DisclosureGroup("More") {
                        Toggle(isOn: binding(\.countsBusy)) {
                            labeled("Plan around my events", "Ideas and free times skip their times")
                        }
                        Toggle(isOn: binding(\.chatSees)) {
                            labeled("The chat can see them", "Only names and times")
                        }
                    }
                }
            }

            Section {
                DisclosureGroup("Using Google or Outlook?") {
                    Text(brand: "Add the account to your iPhone once, and wait. sees it too:\n1. iPhone Settings → Apps → Calendar\n2. Calendar Accounts → Add Account\n3. Pick Google or Outlook and turn on Calendars")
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
    }

    private func calendarRow(_ info: CalendarMirror.Info) -> some View {
        HStack(spacing: 10) {
            Circle().fill(Color(hex: CalendarMirror.color(info, prefs: phone.prefs))).frame(width: 12, height: 12)
            VStack(alignment: .leading, spacing: 1) {
                Text(info.title)
                Text(state(info))
                    .font(.caption)
                    .foregroundStyle(Theme.secondaryText)
            }
        }
    }

    /// "🔔 wait. lets you know", "📅 Your Calendar app lets you know", "Hidden"
    private func state(_ info: CalendarMirror.Info) -> String {
        guard CalendarMirror.isShown(info, prefs: phone.prefs) else { return "Hidden" }
        if phone.prefs.usedAs[info.id] != nil { return "💼 Your work or class hours" }
        if info.kind != .normal { return "Shows on top of the day" }
        return phone.prefs.waitAlerts.contains(info.id) ? "🔔 wait. lets you know" : "📅 Your Calendar app lets you know"
    }

    private func labeled(_ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
            Text(detail)
                .font(.caption)
                .foregroundStyle(Theme.secondaryText)
        }
    }

    private func binding(_ path: WritableKeyPath<CalendarMirror.Prefs, Bool>) -> Binding<Bool> {
        Binding(get: { phone.prefs[keyPath: path] }, set: { phone.prefs[keyPath: path] = $0 })
    }
}

/// One calendar: show it, who lets you know before its events, its color in wait., and
/// whether it's your work or classes ("Used as").
struct CalendarDetailView: View {
    @Environment(ItemStore.self) private var store
    @State private var phone = CalendarService.shared
    @State private var asking = false
    let info: CalendarMirror.Info

    private static let palette: [UInt32] = [0x4A90D9, 0x5BAE6A, 0xE49B3C, 0x9B6BC9, 0xD9534F, 0xC9A227, 0x3FA7A0, 0x8E8E93]

    private var shown: Bool { CalendarMirror.isShown(info, prefs: phone.prefs) }
    private var byWait: Bool { phone.prefs.waitAlerts.contains(info.id) }

    var body: some View {
        Form {
            Section {
                Toggle(isOn: Binding(get: { shown }, set: show)) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(brand: "Show it in wait.")
                        Text(info.source.isEmpty ? "On Home and in your calendar" : "From \(info.source) · on Home and in your calendar")
                            .font(.caption)
                            .foregroundStyle(Theme.secondaryText)
                    }
                }
            }

            if shown && info.kind == .normal {
                Section("Who lets you know before an event?") {
                    choice("🔔 wait.", "Same times your calendar uses, like 30 min before", on: byWait) { setByWait(true) }
                    choice("📅 My Calendar app", "Like always. wait. stays quiet", on: !byWait) { setByWait(false) }
                }

                Section {
                    DisclosureGroup("Only want alerts from wait.?") {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Turn off your Calendar app's alerts (optional):\n1. Open iPhone Settings\n2. Tap Notifications, then Calendar\n3. Turn off Allow Notifications")
                            Text(brand: "This turns off alerts for all your calendars in the Calendar app. wait. can't do it for you.")
                                .foregroundStyle(Theme.secondaryText)
                        }
                        .font(.footnote)
                        .padding(.vertical, 4)
                    }
                }
            }

            if shown {
                Section("Color") {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 8), spacing: 12) {
                        ForEach(swatches, id: \.self) { color in
                            Button {
                                phone.prefs.colors[info.id] = color == info.color ? nil : color
                                Haptics.tap()
                            } label: {
                                Circle()
                                    .fill(Color(hex: color))
                                    .frame(width: 28, height: 28)
                                    .overlay {
                                        if CalendarMirror.color(info, prefs: phone.prefs) == color {
                                            Circle().strokeBorder(Theme.text, lineWidth: 2).padding(-4)
                                        }
                                    }
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(color == info.color ? "Calendar app's color" : "Color")
                        }
                    }
                    .padding(.vertical, 6)
                }
            }

            if shown && info.kind == .normal {
                Section("Is it your work or classes?") {
                    Button {
                        asking = true
                    } label: {
                        HStack {
                            Text(usedAs).foregroundStyle(Theme.text)
                            Spacer()
                            Text("Change").foregroundStyle(Theme.primary)
                        }
                    }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .navigationTitle(info.title)
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("Is “\(info.title)” your work or classes?", isPresented: $asking, titleVisibility: .visible) {
            ForEach(store.schedules) { schedule in
                Button((schedule.area == .school ? "🎓 My " : "💼 My ") + schedule.name + " hours") {
                    link(to: schedule)
                }
            }
            Button("＋ A new job") { link(to: newSchedule(area: .work)) }
            Button("＋ My classes") { link(to: newSchedule(area: .school)) }
            Button("No, just events") { unlink() }
        } message: {
            Text(brand: "Then wait. treats these events as those hours: no typing your shifts twice.")
        }
    }

    /// The Calendar app's color first, then the rest.
    private var swatches: [UInt32] {
        [info.color] + Self.palette.filter { $0 != info.color }.prefix(7)
    }

    private func choice(_ title: String, _ detail: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: on ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(on ? Theme.primary : Theme.secondaryText)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).foregroundStyle(Theme.text)
                    Text(detail)
                        .font(.caption)
                        .foregroundStyle(Theme.secondaryText)
                }
            }
        }
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    /// "💼 My Starbucks hours", "No, just events"
    private var usedAs: String {
        guard let id = phone.prefs.usedAs[info.id], let schedule = store.schedules.first(where: { $0.id == id }) else {
            return "No, just events"
        }
        return (schedule.area == .school ? "🎓 My " : "💼 My ") + schedule.name + " hours"
    }

    private func setByWait(_ on: Bool) {
        if on { phone.prefs.waitAlerts.insert(info.id) } else { phone.prefs.waitAlerts.remove(info.id) }
        Haptics.tap()
    }

    private func show(_ on: Bool) {
        if info.kind == .normal {
            if on { phone.prefs.off.remove(info.id) } else { phone.prefs.off.insert(info.id) }
        } else {
            if on { phone.prefs.turnedOn.insert(info.id) } else { phone.prefs.turnedOn.remove(info.id) }
        }
    }

    private func link(to schedule: Schedule) {
        phone.prefs.usedAs[info.id] = schedule.id
        phone.prefs.asked.insert(info.id)
        Haptics.success()
    }

    private func unlink() {
        phone.prefs.usedAs[info.id] = nil
        phone.prefs.asked.insert(info.id)
    }

    private func newSchedule(area: Item.Area) -> Schedule {
        let schedule = Schedule(name: info.title, area: area)
        store.save(schedule)
        return schedule
    }
}
