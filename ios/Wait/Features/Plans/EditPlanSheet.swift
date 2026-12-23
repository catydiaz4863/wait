import SwiftUI

/// 58.2 Edit plan (host only): the name, day, time, place and who's invited, any time.
/// It stays the same plan. A new day or time asks everyone "Still going?"; anything else is news.
struct EditPlanSheet: View {
    let planId: String
    @Environment(\.dismiss) private var dismiss
    @State private var plans = SharedPlans.shared
    @State private var friends = Friends.shared
    @State private var title: String
    @State private var emoji: String
    @State private var day: Date
    @State private var hasDay: Bool
    @State private var time: Date
    @State private var hasTime: Bool
    @State private var place: String
    /// Only what the host actually changed is sent: no surprise "Still going?".
    @State private var touched: Set<SharedPlan.Kind> = []
    @State private var adding: Set<String> = []
    @State private var removing: Set<String> = []
    @State private var busy = false
    @State private var problem: String?
    private let original: SharedPlan

    init(plan: SharedPlan) {
        planId = plan.id
        original = plan
        _title = State(initialValue: plan.title)
        _emoji = State(initialValue: plan.emoji)
        let start = plan.start
        _day = State(initialValue: start.map { Calendar.current.startOfDay(for: $0.date) }
            ?? Calendar.current.startOfDay(for: Date().addingTimeInterval(86_400)))
        _hasDay = State(initialValue: plan.final.day != nil)
        _time = State(initialValue: start.flatMap { $0.allDay ? nil : $0.date }
            ?? Calendar.current.date(bySettingHour: 19, minute: 0, second: 0, of: Date()) ?? Date())
        _hasTime = State(initialValue: plan.final.time != nil)
        _place = State(initialValue: plan.final.place?.label ?? "")
    }

    /// What people are voting on right now can't be set here: that's the vote's job.
    private func voting(_ kind: SharedPlan.Kind) -> Bool {
        original.openQuestions.contains { $0.kind == kind }
    }

    var body: some View {
        let plan = plans.plan(planId) ?? original
        NavigationStack {
            Form {
                Section {
                    TextField("Name", text: $title)
                    TextField("Emoji", text: $emoji)
                }
                Section {
                    if voting(.day) {
                        LabeledContent("Day", value: "People are voting on it")
                    } else {
                        DatePicker(selection: $day, displayedComponents: .date) {
                            changedLabel("Day", old: original.final.day?.label, now: dayOption?.label)
                        }
                        .onChange(of: day) { hasDay = true; touched.insert(.day) }
                    }
                    if voting(.time) {
                        LabeledContent("Time", value: "People are voting on it")
                    } else if hasDay {
                        if original.final.time == nil {
                            Toggle("Set a time", isOn: $hasTime)
                                .onChange(of: hasTime) { touched.insert(.time) }
                        }
                        if hasTime {
                            DatePicker(selection: $time, displayedComponents: .hourAndMinute) {
                                changedLabel("Time", old: original.final.time?.label, now: timeOption?.label)
                            }
                            .onChange(of: time) { touched.insert(.time) }
                        }
                    }
                    if voting(.place) {
                        LabeledContent("Place", value: "People are voting on it")
                    } else {
                        TextField("Place (optional)", text: $place)
                            .onChange(of: place) { touched.insert(.place) }
                    }
                } header: {
                    Text("When and where")
                }
                invited(plan)
                Section {
                    if let note = notice {
                        Text("📣 Everyone gets: **\(note)**")
                            .font(.subheadline)
                    }
                    if whenChanged {
                        Text("Since the \(original.final.time != nil ? "time" : "day") changed, people going are asked \"Still going?\"")
                            .font(.footnote)
                            .foregroundStyle(Theme.secondaryText)
                    }
                    if let problem { Text(problem).foregroundStyle(Theme.error) }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle("Edit plan")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save(plan) }
                        .fontWeight(.semibold)
                        .disabled(busy || title.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .safeAreaInset(edge: .bottom) {
                Button(notice == nil ? "Save" : "Save and tell everyone") { save(plan) }
                    .buttonStyle(FunButtonStyle())
                    .disabled(busy || title.trimmingCharacters(in: .whitespaces).isEmpty)
                    .padding(16)
            }
        }
        .tint(Theme.primary)
    }

    // MARK: - Invited

    @ViewBuilder
    private func invited(_ plan: SharedPlan) -> some View {
        let people = plan.people.filter { !$0.host }
        Section {
            ForEach(people) { person in
                HStack(spacing: 10) {
                    Avatar(name: person.name, id: person.accountId ?? person.id, size: 30)
                    Text(person.name)
                        .strikethrough(removing.contains(person.id))
                        .foregroundStyle(removing.contains(person.id) ? Theme.secondaryText : Theme.text)
                    Spacer()
                    Button(removing.contains(person.id) ? "Undo" : "Remove") {
                        if removing.contains(person.id) { removing.remove(person.id) } else { removing.insert(person.id) }
                    }
                    .font(.subheadline)
                    .foregroundStyle(removing.contains(person.id) ? Theme.primary : Theme.error)
                    .buttonStyle(.plain)
                }
            }
            let onPlan = Set(plan.people.compactMap(\.accountId))
            let more = friends.friends.filter { !onPlan.contains($0.id) }
            if !more.isEmpty {
                FlowLayout(spacing: 4) {
                    ForEach(more) { friend in
                        FriendToggle(friend: friend, on: adding.contains(friend.id)) {
                            if adding.contains(friend.id) { adding.remove(friend.id) } else { adding.insert(friend.id) }
                        }
                    }
                }
            }
        } header: {
            Text("Invited · \(people.count - removing.count + adding.count)")
        } footer: {
            Text("New people get a normal invite. People you remove just stop seeing it.")
        }
    }

    // MARK: - What changed

    private var dayOption: SharedPlan.Option? {
        guard hasDay, touched.contains(.day), !voting(.day),
              AddOptionSheet.day.string(from: day) != original.final.day?.value else { return nil }
        return .init(label: day.formatted(.dateTime.weekday(.abbreviated).day()), value: AddOptionSheet.day.string(from: day))
    }

    private var timeOption: SharedPlan.Option? {
        guard hasTime, touched.contains(.time), !voting(.time),
              AddOptionSheet.hourMinute.string(from: time) != original.final.time?.value else { return nil }
        return .init(label: AddOptionSheet.timeLabel(time), value: AddOptionSheet.hourMinute.string(from: time))
    }

    private var placeOption: SharedPlan.Option? {
        let clean = place.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, touched.contains(.place), !voting(.place), clean != original.final.place?.label else { return nil }
        return .init(label: String(clean.prefix(60)))
    }

    private var fixed: [SharedPlan.Kind: SharedPlan.Option] {
        var out: [SharedPlan.Kind: SharedPlan.Option] = [:]
        if let dayOption { out[.day] = dayOption }
        if let timeOption { out[.time] = timeOption }
        if let placeOption { out[.place] = placeOption }
        return out
    }

    private func when(day: String?, time: String?) -> String {
        [day, time].compactMap { $0 }.joined(separator: " ")
    }

    private var whenChanged: Bool {
        guard original.state == .decided else { return false }
        let before = when(day: original.final.day?.label, time: original.final.time?.label)
        let after = when(day: dayOption?.label ?? original.final.day?.label, time: timeOption?.label ?? original.final.time?.label)
        return !before.isEmpty && before != after
    }

    /// "Cat changed it: Sat 19 7 PM → Sun 20 6 PM", or the rename.
    private var notice: String? {
        let me = Friends.shared.myName ?? "You"
        if whenChanged {
            let before = when(day: original.final.day?.label, time: original.final.time?.label)
            let after = when(day: dayOption?.label ?? original.final.day?.label, time: timeOption?.label ?? original.final.time?.label)
            return "\(me) changed it: \(before) → \(after)"
        }
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if !name.isEmpty, name != original.title { return "\(me) renamed \(original.title) to \(name)" }
        return nil
    }

    @ViewBuilder
    private func changedLabel(_ label: String, old: String?, now: String?) -> some View {
        if let old, let now, old != now {
            HStack(spacing: 6) {
                Text(label)
                Text(old).strikethrough().foregroundStyle(Theme.secondaryText).font(.footnote)
            }
        } else {
            Text(label)
        }
    }

    private func save(_ plan: SharedPlan) {
        busy = true
        problem = nil
        Task {
            defer { busy = false }
            do {
                try await plans.edit(plan, title: title, emoji: emoji, fixed: fixed)
                for person in plan.people where removing.contains(person.id) {
                    try await plans.remove(person, from: plan)
                }
                if !adding.isEmpty { try await plans.invite(plan, friends: Array(adding)) }
                await plans.load()
                Haptics.success()
                dismiss()
            } catch {
                problem = error.localizedDescription
            }
        }
    }
}
