import SwiftUI

/// Where a new thing starts: now (Home), a day or a tapped time (Calendar).
struct AddStart: Identifiable {
    let id = UUID()
    var day: Date?
    var time: Date?
    var minutes: Int?
    /// Friends already invited: a free spot tapped in "👥 See with…" (40.3).
    var invite: [String] = []
    /// They came from one of my circles (counts toward "Make this an occasion?").
    var fromCircle = false
    /// Under the time: "From the spot you tapped · you're both free".
    var note: String?
    /// What it starts as (a tip's "Make an occasion" starts on 🎊 Occasion).
    var kind: AddDraft.Kind?
    /// 📅 Plan it on a list thing (48.3): its name and where it is.
    var title: String?
    var place: String?
}

/// The round + on Home and the Calendar (37.1).
struct AddButton: View {
    /// Big and round, floating bottom right above the tabs (39.4).
    var floating = false
    let action: () -> Void

    /// Space left under a list so its last row can scroll clear of the floating +.
    static let floatingRoom: CGFloat = 84

    var body: some View {
        let size: CGFloat = floating ? 58 : 44
        Button(action: action) {
            Image(systemName: "plus")
                .font(floating ? .title.weight(.semibold) : .title3.weight(.semibold))
                .foregroundStyle(Theme.onPrimary)
                .frame(width: size, height: size)
                .background(Theme.primary, in: Circle())
                .shadow(color: .black.opacity(floating ? 0.3 : 0.18), radius: floating ? 10 : 4, y: floating ? 6 : 3)
        }
        .buttonStyle(.borderless)
        .accessibilityLabel("Add something")
    }
}

/// The simple Add form (37.2–37.7): a name, Event · To-do · 🎊 Occasion, when, where,
/// who. The extras stay hidden until tapped. An occasion opens the fun setup (37.6, 37.8).
struct AddView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var draft: AddDraft
    /// Set: the fun occasion setup is showing instead.
    @State private var occasion: SharedPlanDraft?
    @State private var editingWhen = false
    @State private var invitingPeople = false
    @State private var askingFriend = false
    @State private var askFriend: Friends.Friend?
    @State private var busy = false
    @State private var problem: String?
    @State private var friends = Friends.shared
    /// Under the time, until I change it (40.3).
    private let whenNote: String?
    @FocusState private var titleFocused: Bool
    private let store = ItemStore.shared

    init(start: AddStart) {
        var draft = AddDraft(now: Date(), calendar: .current, on: start.day, at: start.time, minutes: start.minutes)
        draft.invite = Set(start.invite)
        draft.usedCircle = start.fromCircle
        if let kind = start.kind { draft.kind = kind }
        if let title = start.title { draft.title = title }
        if let place = start.place { draft.place = place }
        if draft.kind == .todo { draft.becameTodo() }
        _draft = State(initialValue: draft)
        whenNote = start.note
    }

    var body: some View {
        if let occasion {
            NewPlanView(draft: occasion, onBack: {
                // Back to a plain event, keeping what I typed.
                draft.kind = .event
                draft.noOccasion = true
                self.occasion = nil
            })
        } else {
            form
        }
    }

    private var now: Date { Date() }

    private var form: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    TextField("What’s happening?", text: $draft.title, axis: .vertical)
                        .font(.system(size: 26, weight: .heavy))
                        .focused($titleFocused)
                        .submitLabel(.done)
                        .padding(.vertical, 4)

                    AddKindPicker(kind: Binding(get: { draft.kind }, set: pick))

                    if draft.kind == .todo {
                        todoWhen
                        fieldsCard { askRow }
                    } else {
                        if editingWhen { eventWhen }
                        fieldsCard {
                            if !editingWhen {
                                AddField(icon: "🗓", placeholder: "When", value: draft.whenText(now: now, calendar: .current),
                                         sub: whenNote) {
                                    withAnimation(.snappy) { editingWhen = true }
                                }
                                Divider()
                            }
                            placeRow
                            if Friends.shared.isAvailable && draft.canInvite {
                                Divider()
                                inviteRow
                            }
                        }
                        if let why = draft.occasionWhy { occasionCard(why) }
                    }

                    extras

                    if draft.kind == .todo {
                        Text(draft.dayPick == .someday
                             ? "No date: it goes in ✅ To-dos › Anytime. Nothing lands on your calendar."
                             : "No time: it shows at the top of that day. “✨ Find me a time” is only used when you tap it.")
                            .font(.caption).foregroundStyle(Theme.secondaryText).padding(.horizontal, 4)
                    }

                    if let problem {
                        Text(problem).font(.footnote).foregroundStyle(Theme.error)
                    }

                    Button(buttonTitle, action: save)
                        .buttonStyle(FunButtonStyle())
                        .disabled(draft.cleanTitle.isEmpty || busy)
                        .opacity(draft.cleanTitle.isEmpty ? 0.5 : 1)
                        .padding(.top, 8)
                }
                .padding(16)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Theme.background)
            .navigationTitle("New")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
            .onAppear { titleFocused = true }
            .sheet(isPresented: $invitingPeople) {
                InvitePeopleSheet(draft: $draft)
            }
            .sheet(isPresented: $askingFriend) {
                AskFriendPicker(picked: $askFriend)
                    .presentationDetents([.medium, .large])
            }
        }
        .tint(Theme.primary)
    }

    private var buttonTitle: String {
        if busy { return "One sec…" }
        if draft.kind == .todo, let askFriend { return "Send to \(askFriend.displayName) 📨" }
        if draft.canInvite && !draft.invite.isEmpty {
            return "Send invite to \(draft.invite.count) 🎉"
        }
        return "Add it"
    }

    /// Picking 🎊 Occasion opens the fun setup, the day set.
    private func pick(_ kind: AddDraft.Kind) {
        Haptics.tap()
        if kind == .occasion {
            occasion = draft.occasion(now: now, calendar: .current)
            return
        }
        draft.kind = kind
        if kind == .todo { draft.becameTodo() }
        // To-dos can't be This week / No date as events, and vice versa.
        if kind == .event, draft.dayPick == .thisWeek || draft.dayPick == .someday { draft.dayPick = .today }
        if kind == .event, draft.timePick == .dueBy || draft.timePick == .findTime { draft.timePick = .anyTime }
    }

    // MARK: - Cards

    private func fieldsCard<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(spacing: 0) { content() }
            .padding(.horizontal, 14)
            .padding(.vertical, 4)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private var placeRow: some View {
        HStack(spacing: 12) {
            Text("📍").font(.system(size: 20)).frame(width: 26)
            TextField("Where (optional)", text: $draft.place)
                .textContentType(.fullStreetAddress)
        }
        .padding(.vertical, 12)
    }

    private var inviteRow: some View {
        Button { invitingPeople = true } label: {
            HStack(spacing: 12) {
                Text("👥").font(.system(size: 20)).frame(width: 26)
                if draft.invite.isEmpty {
                    Text("Invite people (optional)").foregroundStyle(Theme.secondaryText)
                    Spacer()
                } else {
                    FaceStack(people: invited.map { (id: $0.id, name: $0.displayName) }, size: 28, limit: 5)
                    Spacer()
                    Text(inviteLabel).font(.subheadline).foregroundStyle(Theme.secondaryText)
                }
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Theme.secondaryText)
            }
            .padding(.vertical, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var invited: [Friends.Friend] { friends.friends.filter { draft.invite.contains($0.id) } }

    /// "Girls · 4" when it's exactly a circle, else "4 people".
    private var inviteLabel: String {
        let match = CircleText.usable(store.circles, available: friends.friends)
            .first { Set($0.members) == draft.invite }
        if let match { return "\(match.circle.name) · \(draft.invite.count)" }
        return draft.invite.count == 1 ? (invited.first?.displayName ?? "1 person") : "\(draft.invite.count) people"
    }

    private var askRow: some View {
        Button { askingFriend = true } label: {
            HStack(spacing: 12) {
                Text("🙋").font(.system(size: 20)).frame(width: 26)
                if let askFriend {
                    Text("\(askFriend.displayName) does it").foregroundStyle(Theme.text)
                    Spacer()
                    Button { self.askFriend = nil } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.secondaryText)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Do it myself")
                } else {
                    Text("Ask a friend to do it (optional)").foregroundStyle(Theme.secondaryText)
                    Spacer()
                    Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Theme.secondaryText)
                }
            }
            .padding(.vertical, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!Friends.shared.isAvailable)
    }

    // MARK: - When (37.3, 37.7)

    private var eventWhen: some View {
        AddWhenCard(draft: $draft, forTodo: false) {
            occasion = draft.occasion(now: now, calendar: .current)
            occasion?.dayIsSet = false
        }
    }

    private var todoWhen: some View {
        AddWhenCard(draft: $draft, forTodo: true, notSure: nil)
    }

    // MARK: - Make this an occasion? (37.5)

    private func occasionCard(_ why: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Text("🎊").font(.system(size: 26))
                VStack(alignment: .leading, spacing: 2) {
                    Text("Make this an occasion?").font(.body.weight(.bold))
                    Text(why).font(.caption)
                }
            }
            HStack(spacing: 8) {
                Button {
                    Haptics.tap()
                    occasion = draft.occasion(now: now, calendar: .current)
                } label: {
                    Text("Make it an occasion ✨")
                        .font(.subheadline.weight(.bold))
                        .frame(maxWidth: .infinity, minHeight: 38)
                        .foregroundStyle(Theme.onPrimary)
                        .background(Theme.primary, in: Capsule())
                }
                .buttonStyle(.plain)
                Button {
                    withAnimation { draft.noOccasion = true; draft.link = false }
                } label: {
                    Text("No thanks")
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 14)
                        .frame(minHeight: 38)
                        .foregroundStyle(Theme.text)
                        .background(Theme.surfaceSecondary, in: Capsule())
                }
                .buttonStyle(.plain)
            }
            Text("No thanks: a normal event. People you invite can still say if they’re going.")
                .font(.caption2).foregroundStyle(Theme.secondaryText)
        }
        .padding(12)
        .background(Theme.primarySoft, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(Theme.primary.opacity(0.35), lineWidth: 1.5))
        .transition(.opacity.combined(with: .move(edge: .top)))
    }

    // MARK: - Extras: Repeat · Remind me · Note · Must happen

    private var extras: some View {
        VStack(alignment: .leading, spacing: 8) {
            FlowLayout(spacing: 6) {
                Menu {
                    Picker("Repeat", selection: $draft.repeatPick) {
                        Text("Never").tag(AddDraft.RepeatPick?.none)
                        ForEach(AddDraft.RepeatPick.allCases) { Text($0.label).tag(Optional($0)) }
                    }
                } label: {
                    ExtraChip(text: draft.repeatPick.map { "🔁 \($0.label)" } ?? "🔁 Repeat", on: draft.repeatPick != nil)
                }
                Menu {
                    Picker("Remind me", selection: $draft.remindPick) {
                        Text("My usual").tag(AddDraft.RemindPick?.none)
                        ForEach(AddDraft.RemindPick.allCases) { Text($0.label).tag(Optional($0)) }
                    }
                } label: {
                    ExtraChip(text: draft.remindPick.map { "🔔 \($0.label)" } ?? "🔔 Remind me", on: draft.remindPick != nil)
                }
                Button {
                    withAnimation(.snappy) { draft.note = draft.note == nil ? "" : nil }
                } label: {
                    ExtraChip(text: "📝 Note", on: draft.note != nil)
                }
                .buttonStyle(.plain)
                if draft.kind == .event {
                    Button {
                        draft.must.toggle()
                        Haptics.tap()
                    } label: {
                        ExtraChip(text: "⭐ Must happen", on: draft.must)
                    }
                    .buttonStyle(.plain)
                }
            }
            if draft.note != nil {
                TextField("Add a note", text: Binding(get: { draft.note ?? "" }, set: { draft.note = $0 }), axis: .vertical)
                    .lineLimit(2...6)
                    .padding(12)
                    .background(Theme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
        }
    }

    // MARK: - Saving

    private func save() {
        guard !draft.cleanTitle.isEmpty else { return }
        var item = draft.item(now: now, calendar: .current)
        if draft.kind == .todo, draft.timePick == .findTime, askFriend == nil {
            // Asked for it: the first free stretch that day (stays day-only when nothing's free).
            item = store.withFoundTime(item, now: now) ?? item
        }
        if draft.kind == .todo, let friend = askFriend {
            // Their to-do, not mine: it goes to them as an ask.
            busy = true
            Task {
                defer { busy = false }
                do {
                    try await friends.sendAsk(FriendAskDraft(friendName: friend.displayName, item: item), to: friend)
                    Haptics.success()
                    dismiss()
                } catch {
                    problem = error.localizedDescription
                }
            }
            return
        }
        store.add(item)
        Haptics.light()
        guard draft.canInvite, !draft.invite.isEmpty else { return dismiss() }
        busy = true
        Task {
            defer { busy = false }
            do {
                try await friends.share(item, with: Array(draft.invite).sorted())
                dismiss()
            } catch {
                problem = "Added, but the invite didn’t go out: \(error.localizedDescription)"
            }
        }
    }
}

// MARK: - Pieces

/// 📅 Event · ✅ To-do · 🎊 Occasion.
struct AddKindPicker: View {
    @Binding var kind: AddDraft.Kind

    var body: some View {
        HStack(spacing: 0) {
            ForEach(AddDraft.Kind.allCases) { option in
                let on = option == kind
                Button { kind = option } label: {
                    Text(option.label)
                        .font(.subheadline.weight(.bold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .frame(maxWidth: .infinity, minHeight: 34)
                        .foregroundStyle(on ? Theme.text : Theme.secondaryText)
                        .background {
                            if on {
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .fill(Theme.surface)
                                    .shadow(color: .black.opacity(0.1), radius: 2, y: 1)
                            }
                        }
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(3)
        .background(Theme.surfaceSecondary, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

/// One row on the Add form: an emoji, the value (or a gray placeholder), a chevron.
struct AddField: View {
    let icon: String
    let placeholder: String
    let value: String
    var sub: String?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Text(icon).font(.system(size: 20)).frame(width: 26)
                VStack(alignment: .leading, spacing: 2) {
                    Text(value.isEmpty ? placeholder : value)
                        .foregroundStyle(value.isEmpty ? Theme.secondaryText : Theme.text)
                    if let sub { Text(sub).font(.caption).foregroundStyle(Theme.secondaryText) }
                }
                Spacer()
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Theme.secondaryText)
            }
            .padding(.vertical, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// An extra that's off until tapped: "🔁 Repeat", lit as "🔁 Every week".
struct ExtraChip: View {
    let text: String
    let on: Bool

    var body: some View {
        Text(text)
            .font(.footnote.weight(.semibold))
            .padding(.horizontal, 12)
            .frame(height: 32)
            .foregroundStyle(on ? Theme.onPrimary : Theme.text)
            .background(on ? Theme.primary : Theme.surface, in: Capsule())
            .overlay(Capsule().strokeBorder(on ? .clear : Theme.border))
    }
}

/// 🗓 WHEN: quick picks first, the wheel only if you want it (37.3, 37.7).
struct AddWhenCard: View {
    @Binding var draft: AddDraft
    let forTodo: Bool
    /// "🤷 Not sure when?": let people vote (events only).
    let notSure: (() -> Void)?
    @State private var showsCalendar = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("🗓 WHEN").font(.caption.weight(.bold)).tracking(0.5).foregroundStyle(Theme.secondaryText)
            FlowLayout(spacing: 6) {
                if forTodo {
                    PlanChip(text: "No date", selected: draft.dayPick == .someday) { setDay(.someday) }
                }
                PlanChip(text: "Today", selected: draft.dayPick == .today) { setDay(.today) }
                PlanChip(text: "Tomorrow", selected: draft.dayPick == .tomorrow) { setDay(.tomorrow) }
                if forTodo {
                    PlanChip(text: "This week", selected: draft.dayPick == .thisWeek) { setDay(.thisWeek) }
                    PlanChip(text: draft.dayPick == .picked || draft.dayPick == .suggested
                             ? "📅 " + AddDraft.chipLabel(draft.dayPick == .picked ? draft.pickedDay : draft.suggestedDay, calendar: .current)
                             : "📅 Pick",
                             selected: draft.dayPick == .picked || draft.dayPick == .suggested) {
                        if draft.dayPick == .suggested { draft.pickedDay = draft.suggestedDay }
                        setDay(.picked)
                        withAnimation(.snappy) { showsCalendar.toggle() }
                    }
                } else {
                    PlanChip(text: AddDraft.chipLabel(draft.suggestedDay, calendar: .current),
                             selected: draft.dayPick == .suggested) { setDay(.suggested) }
                    PlanChip(text: draft.dayPick == .picked ? AddDraft.chipLabel(draft.pickedDay, calendar: .current) : "Pick a day",
                             selected: draft.dayPick == .picked) {
                        setDay(.picked)
                        withAnimation(.snappy) { showsCalendar.toggle() }
                    }
                }
            }
            if forTodo {
                if draft.dayPick != .someday && draft.dayPick != .thisWeek {
                    FlowLayout(spacing: 6) {
                        PlanChip(text: "No time", selected: draft.timePick == .anyTime) { draft.timePick = .anyTime }
                        PlanChip(text: "✨ Find me a time", selected: draft.timePick == .findTime) { draft.timePick = .findTime }
                        PlanChip(text: "🕐 I'll pick", selected: draft.timePick == .exact) { draft.timePick = .exact }
                        PlanChip(text: "Due by…", selected: draft.timePick == .dueBy) { draft.timePick = .dueBy }
                    }
                }
                if draft.timePick == .exact || draft.timePick == .dueBy, draft.dayPick != .someday, draft.dayPick != .thisWeek {
                    DatePicker(draft.timePick == .dueBy ? "Due by" : "At", selection: $draft.start, displayedComponents: .hourAndMinute)
                        .font(.subheadline.weight(.semibold))
                }
            } else {
                FlowLayout(spacing: 6) {
                    ForEach([PartOfDay.morning, .afternoon, .evening], id: \.self) { part in
                        PlanChip(text: part.label, selected: draft.timePick == .part(part)) {
                            draft.timePick = draft.timePick == .part(part) ? .anyTime : .part(part)
                        }
                    }
                    PlanChip(text: "Set a time", selected: draft.timePick == .exact) {
                        draft.timePick = draft.timePick == .exact ? .anyTime : .exact
                    }
                }
                if draft.timePick == .exact {
                    HStack(spacing: 8) {
                        timeBox($draft.start)
                        Text("to").foregroundStyle(Theme.secondaryText)
                        timeBox($draft.end)
                    }
                    .onChange(of: draft.start) { old, new in
                        // Moving the start keeps the length.
                        draft.end = draft.end.addingTimeInterval(new.timeIntervalSince(old))
                    }
                }
            }
            if showsCalendar && draft.dayPick == .picked {
                DatePicker("Day", selection: $draft.pickedDay, in: Calendar.current.startOfDay(for: Date())...,
                           displayedComponents: .date)
                    .datePickerStyle(.graphical)
            }
            if let notSure {
                Divider()
                Button(action: notSure) {
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("🤷 Not sure when?").font(.body.weight(.bold)).foregroundStyle(Theme.text)
                            Text("Let people vote. That makes it an occasion 🎊").font(.caption).foregroundStyle(Theme.secondaryText)
                        }
                        Spacer()
                        Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Theme.secondaryText)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private func setDay(_ pick: AddDraft.DayPick) {
        draft.dayPick = pick
        draft.dayChosen = true
        if pick != .picked { showsCalendar = false }
        if pick == .someday || pick == .thisWeek, draft.timePick != .anyTime { draft.timePick = .anyTime }
        if !forTodo, draft.timePick == .findTime || draft.timePick == .dueBy { draft.timePick = .anyTime }
    }

    private func timeBox(_ time: Binding<Date>) -> some View {
        DatePicker("", selection: time, displayedComponents: .hourAndMinute)
            .labelsHidden()
            .frame(maxWidth: .infinity)
            .padding(.vertical, 4)
            .background(Theme.surfaceSecondary, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

// MARK: - 37.4 Invite people

/// A circle, friends, or a link.
struct InvitePeopleSheet: View {
    @Binding var draft: AddDraft
    @Environment(\.dismiss) private var dismiss
    @State private var friends = Friends.shared
    private let store = ItemStore.shared

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if !CircleText.usable(store.circles, available: friends.friends).isEmpty {
                        PlanCard(title: nil) {
                            CircleChips(selected: $draft.invite, available: friends.friends)
                        }
                    }
                    PlanCard(title: nil) {
                        Text(draft.invite.isEmpty ? "FRIENDS" : "FRIENDS · \(draft.invite.count) PICKED")
                            .font(.caption.weight(.bold)).tracking(0.5).foregroundStyle(Theme.secondaryText)
                        if friends.friends.isEmpty {
                            Text("No friends yet. Add them with their code in You.")
                                .font(.subheadline).foregroundStyle(Theme.secondaryText)
                        } else {
                            FlowLayout(spacing: 4) {
                                ForEach(friends.friends) { friend in
                                    FriendToggle(friend: friend, on: draft.invite.contains(friend.id)) {
                                        if draft.invite.contains(friend.id) {
                                            draft.invite.remove(friend.id)
                                        } else {
                                            draft.invite.insert(friend.id)
                                        }
                                    }
                                }
                            }
                            if let note = CircleChips.leftOut(selected: draft.invite, available: friends.friends,
                                                              circles: store.circles) {
                                Text(note).font(.caption).foregroundStyle(Theme.secondaryText)
                            }
                        }
                    }
                    PlanCard(title: nil) {
                        Toggle(isOn: $draft.link) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("🔗 Invite with a link").font(.body.weight(.semibold))
                                Text(brand: "For people without wait. They answer in their browser.")
                                    .font(.footnote).foregroundStyle(Theme.secondaryText)
                            }
                        }
                        if draft.link {
                            Divider()
                            Text("📍 Who sees the address?").font(.body.weight(.semibold))
                            HStack(spacing: 6) {
                                PlanChip(text: "Everyone", selected: draft.everyoneSeesAddress) { draft.everyoneSeesAddress = true }
                                PlanChip(text: "I approve each one", selected: !draft.everyoneSeesAddress) {
                                    draft.everyoneSeesAddress = false
                                }
                            }
                            Text(draft.everyoneSeesAddress
                                 ? "Everyone invited sees the address, people with the link too."
                                 : "Friends see it. Others see the area until you say yes.")
                                .font(.footnote).foregroundStyle(Theme.secondaryText)
                        }
                    }
                }
                .padding(16)
            }
            .background(Theme.background)
            .navigationTitle("Invite people")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }.fontWeight(.semibold)
                }
            }
            .onChange(of: draft.invite) { _, picked in
                draft.usedCircle = CircleText.usable(store.circles, available: friends.friends)
                    .contains { !$0.members.isEmpty && Set($0.members).isSubset(of: picked) }
            }
            .task { if friends.friends.isEmpty { await friends.load() } }
        }
        .tint(Theme.primary)
    }
}

/// Picks the one friend to ask to do a to-do.
struct AskFriendPicker: View {
    @Binding var picked: Friends.Friend?
    @Environment(\.dismiss) private var dismiss
    @State private var friends = Friends.shared

    var body: some View {
        NavigationStack {
            List {
                if friends.friends.isEmpty {
                    Text("No friends yet. Add them with their code in You.").foregroundStyle(Theme.secondaryText)
                }
                ForEach(friends.friends) { friend in
                    Button {
                        picked = friend
                        Haptics.tap()
                        dismiss()
                    } label: {
                        HStack(spacing: 12) {
                            Avatar(name: friend.displayName, id: friend.id)
                            Text(friend.displayName).foregroundStyle(Theme.text)
                            Spacer()
                            if picked?.id == friend.id {
                                Image(systemName: "checkmark").foregroundStyle(Theme.primary)
                            }
                        }
                    }
                }
            }
            .navigationTitle("Who should do it?")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
            .task { if friends.friends.isEmpty { await friends.load() } }
        }
        .tint(Theme.primary)
    }
}
