import SwiftUI

// wait.'s answer in the chat (and the debrief): what it added or changed as cards,
// list changes, suggestions, places nearby, what it learned, heads-ups and Undo.

/// One item card in a reply, with what happened to it.
private struct CardRow: Identifiable {
    let item: Item
    let tag: String?
    let change: CaptureChange?
    var id: String { item.id }
}

/// What wait. did and said for one message.
struct ReplyBubble: View {
    let result: CaptureResult
    let undone: Bool
    /// The item as it is now (I may have edited it since).
    let current: (Item) -> Item
    let open: (Item) -> Void
    /// Where a plan is now (to show which suggestion I picked).
    let location: (String) -> String?
    /// What's on my lists for a plan ("While you're at Target: conditioner").
    let errands: (Item) -> [PlanLinks.Errands]
    let choose: (PlaceSuggestion) -> Void
    let undo: () -> Void
    /// Tapping a list or habit card opens it.
    let openLink: (ChatLink) -> Void
    /// The newest reply in the chat: only its Add these and choices can be tapped.
    var isLatest = false
    /// Add these: saves what was proposed.
    var add: () -> Void = {}
    /// Tapping a choice says it, like typing it.
    var say: ((String) -> Void)? = nil

    @Environment(ItemStore.self) private var store
    /// "When am I free?": the time I tapped (it's added then).
    @State private var pickedFree: Date?
    /// Picked-time to-dos I moved to one of the other times.
    @State private var switched: [String: Date] = [:]
    /// Clashes (31.4): which ones show more times, and what I did ("✅ Moved to 3:30 PM").
    @State private var clashPicking: Set<String> = []
    @State private var clashDone: [String: String] = [:]
    /// "When do you want me to remind you?": what I tapped for each ("Someday" or a time).
    @State private var answered: [String: String] = [:]
    /// "📍 Tag Target?": My places, and the editor it opens.
    @State private var myPlaces = MyPlaces.load()
    @State private var editingPlace: MyPlaceEditor.Target?
    @State private var tagged: Set<String> = []
    /// "🗳 Make it a shared plan": the New plan screen it opens.
    @State private var makingPlan: SharedPlanDraft?
    /// 🛒 Pick groceries for a recipe the chat just added (60.2).
    @State private var pickingFor: ListEntry?

    /// "🏋️ Gym logged for today · 2 of 3 this week"
    private func habitLine(_ change: HabitChange) -> String {
        let day = CaptureMapper.habitDayName(change.day, now: Date(), calendar: .current)
        guard change.checked else { return "\(change.habit.emoji) Took \(change.habit.name) off \(day)" }
        let progress = store.progress(change.habit)
        return "\(change.habit.emoji) \(change.habit.name) logged for \(day) · "
            + "\(progress.thisWeek) of \(progress.target) this week"
    }

    var body: some View {
        WaitBubble {
            if result.proposal {
                proposalView
            } else {
            VStack(alignment: .leading, spacing: 12) {
                if let answer = result.answer {
                    Text(answer)
                        .font(.body)
                        .lineSpacing(3)
                        .fixedSize(horizontal: false, vertical: true)
                    cards(result.answerItems.map { CardRow(item: $0, tag: PastPlans.tag($0), change: nil) })
                }

                if let summary = result.summary {
                    Text(summary)
                        .font(.body)
                        .lineSpacing(3)
                        .fixedSize(horizontal: false, vertical: true)
                } else if result.isEmpty && result.answer == nil && result.question == nil && result.freeTimes == nil {
                    Text("I didn't catch anything to add or change.")
                }

                if let poll = result.poll { pollCard(poll) }

                cards(result.created.filter { $0.sessionFor == nil }.map { CardRow(item: $0, tag: "New", change: nil) })
                ForEach(result.created.filter { result.copiedFrom[$0.id] != nil }) { made in
                    if let past = result.copiedFrom[made.id] { CopiedFromView(past: past, made: made) }
                }
                cards(result.changes.map { CardRow(item: $0.after, tag: Self.tag(for: $0.kind), change: $0) })
                ForEach(ListCardRow.rows(for: result)) { row in
                    Button { openLink(.list(row.list.id)) } label: { ListCard(row: row) }
                        .buttonStyle(.plain)
                        .disabled(undone)
                    if let recipe = row.recipe, !undone {
                        Button("🛒 Pick groceries") { pickingFor = recipe }
                            .font(.subheadline.weight(.bold))
                            .buttonStyle(.borderedProminent)
                            .buttonBorderShape(.capsule)
                            .tint(Theme.primary)
                    }
                }

                if !undone {
                    ForEach(errandRows) { row in
                        Button { openLink(.list(row.errands.list.id)) } label: { ErrandCard(row: row) }
                            .buttonStyle(.plain)
                    }
                }

                if !result.suggestions.isEmpty && !undone {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Need a spot? From your lists:")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(Theme.secondaryText)
                        ForEach(result.suggestions) { suggestion in
                            SuggestionChip(
                                suggestion: suggestion,
                                chosen: location(suggestion.itemId) == suggestion.entry.text,
                                choose: { choose(suggestion) })
                        }
                    }
                }

                if let discover = result.discover, !undone {
                    NearbySection(discover: discover, found: result.nearby, note: result.nearbyNote)
                }

                if !result.remembered.isEmpty || !result.forgotten.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(result.remembered) { memory in
                            Label("I'll remember: \(memory.text)", systemImage: "brain")
                        }
                        ForEach(result.forgotten) { memory in
                            Label("Forgot: \(memory.text)", systemImage: "eraser")
                        }
                    }
                    .font(.footnote)
                    .foregroundStyle(Theme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
                    .strikethrough(undone)
                }

                if !result.habitEdits.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(result.habitEdits) { edit in
                            Button { openLink(.habit(edit.after.id)) } label: {
                                HStack(spacing: 6) {
                                    Text(CaptureMapper.habitEditLine(edit))
                                        .multilineTextAlignment(.leading)
                                    Image(systemName: "chevron.right")
                                        .font(.caption2.weight(.semibold))
                                }
                            }
                            .buttonStyle(.plain)
                            .disabled(undone)
                        }
                    }
                    .font(.footnote)
                    .foregroundStyle(Theme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
                    .strikethrough(undone)
                }

                if !result.habitChanges.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(result.habitChanges) { change in
                            Button { openLink(.habit(change.habit.id)) } label: {
                                HStack(spacing: 6) {
                                    Text(habitLine(change))
                                        .multilineTextAlignment(.leading)
                                    Image(systemName: "chevron.right")
                                        .font(.caption2.weight(.semibold))
                                }
                            }
                            .buttonStyle(.plain)
                            .disabled(undone)
                        }
                    }
                    .font(.footnote)
                    .foregroundStyle(Theme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
                    .strikethrough(undone)
                }

                ReplyLinks(result: result, undone: undone)

                if !result.scheduleChanges.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(result.scheduleChanges) { change in
                            Label(CaptureMapper.scheduleLine(change), systemImage: "briefcase")
                        }
                    }
                    .font(.footnote)
                    .foregroundStyle(Theme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
                    .strikethrough(undone)
                }

                if let free = result.freeTimes {
                    freeTimes(free)
                }

                if !result.pickedTimes.isEmpty && !undone {
                    Label(Self.pickedLine(result), systemImage: "clock.badge.checkmark")
                        .font(.footnote)
                        .foregroundStyle(Theme.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                    otherTimes
                }

                if !undone {
                    ForEach(Array(Deadlines.booked(in: result.created).enumerated()), id: \.offset) { _, group in
                        Label(
                            Deadlines.bookedLine(group.sessions, deadline: group.deadline, now: Date(), calendar: .current),
                            systemImage: "calendar.badge.clock")
                            .font(.footnote)
                            .foregroundStyle(Theme.secondaryText)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                if !result.headsUp.isEmpty && !undone {
                    let clashes = self.clashes
                    let asked = Set(clashes.map(\.note.id)).union(clashDone.keys)
                    let rest = result.headsUp.filter { !asked.contains($0.id) }
                    if !rest.isEmpty {
                        HeadsUp(notes: rest)
                    }
                    clashSection(clashes)
                }

                if let question = result.question {
                    Text(question)
                        .font(.body.weight(.semibold))
                        .fixedSize(horizontal: false, vertical: true)
                }

                if !result.whenChoices.isEmpty && !undone {
                    whenPicker
                }

                if !undone, let offer = tagOffer {
                    Button {
                        Offers.answer(offer.id)
                        tagged.insert(offer.id)
                        editingPlace = offer.suggestion.map { .new($0) } ?? .named(offer.name)
                    } label: {
                        Label("Tag \(offer.name) so I can remind you there?", systemImage: "mappin.and.ellipse")
                            .font(.footnote.weight(.semibold))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(Theme.surfaceSecondary, in: Capsule())
                            .foregroundStyle(Theme.text)
                    }
                    .buttonStyle(.plain)
                }

                choicesRow

                if let look = result.pastLook { PastFootnote(look: look) }

                if !result.isEmpty {
                    HStack {
                        Spacer()
                        if undone {
                            Label("Undone", systemImage: "arrow.uturn.backward")
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(Theme.secondaryText)
                        } else {
                            Button(action: undo) {
                                Label("Undo", systemImage: "arrow.uturn.backward")
                                    .font(.footnote.weight(.semibold))
                            }
                            .buttonStyle(.borderless)
                        }
                    }
                }
            }
            .opacity(undone ? 0.55 : 1)
            }
        }
        // Out here, not on the button: the button goes away once tapped.
        .myPlacesEditor($editingPlace, places: $myPlaces)
    }

    // MARK: - Talking it through

    /// What wait. proposes, with Add these. Nothing's saved until then.
    private var proposalView: some View {
        let items = result.created.filter { $0.sessionFor == nil } + result.changes.map(\.after)
        return VStack(alignment: .leading, spacing: 12) {
            if let answer = result.answer {
                Text(answer)
                    .font(.body)
                    .lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
            }
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                    if index > 0 { Divider() }
                    proposalRow(item)
                }
                if isLatest {
                    Button(action: add) {
                        Text(items.count == 1 ? "Add it" : "Add these")
                            .font(.body.weight(.semibold))
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .background(Theme.primary, in: Capsule())
                            .foregroundStyle(Theme.onPrimary)
                    }
                    .buttonStyle(.plain)
                    .padding(.top, 8)
                } else {
                    Text("Not added")
                        .font(.footnote)
                        .foregroundStyle(Theme.secondaryText)
                        .padding(.top, 6)
                }
            }
            .padding(12)
            .background(Theme.background, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            choicesRow
        }
    }

    private func proposalRow(_ item: Item) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(Self.proposalTime(item))
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.primary)
                .frame(width: 70, alignment: .leading)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title)
                    .font(.body.weight(.semibold))
                    .fixedSize(horizontal: false, vertical: true)
                let day = Self.proposalDay(item)
                if !day.isEmpty {
                    Text(day)
                        .font(.caption)
                        .foregroundStyle(Theme.secondaryText)
                }
            }
        }
        .padding(.vertical, 8)
    }

    static func proposalTime(_ item: Item) -> String {
        guard let start = item.startAt, item.timePrecision == .exact else { return "Any time" }
        return start.formatted(date: .omitted, time: .shortened)
    }

    /// "Today · until 9:00 PM", "Saturday".
    static func proposalDay(_ item: Item, calendar: Calendar = .current) -> String {
        guard let start = item.startAt else { return "" }
        let day: String
        if calendar.isDateInToday(start) { day = "Today" }
        else if calendar.isDateInTomorrow(start) { day = "Tomorrow" }
        else { day = start.formatted(.dateTime.weekday(.wide).month(.abbreviated).day()) }
        guard let end = item.endAt, item.timePrecision == .exact, end > start else { return day }
        return "\(day) · until \(end.formatted(date: .omitted, time: .shortened))"
    }

    /// 34.24: a group plan with things still open. Make it a shared plan (34.10, filled in),
    /// or just add it like any plan.
    @ViewBuilder
    private func pollCard(_ poll: SharedPlanDraft) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            PlanHero(title: poll.title, emoji: poll.emoji,
                     subtitle: poll.questions.count > 1
                        ? "🪜 In rounds · " + poll.questions.map { $0.kind.shortName }.joined(separator: ", then ")
                        : "⚡ " + (poll.questions.first?.text ?? ""))
            VStack(alignment: .leading, spacing: 2) {
                ForEach(poll.questions) { question in
                    Text("\(question.kind.icon) " + question.options.map(\.label).joined(separator: " · "))
                        .font(.footnote)
                        .foregroundStyle(Theme.secondaryText)
                }
            }
            if isLatest && !undone {
                Button("🎊 Make it an occasion") { makingPlan = poll }
                    .buttonStyle(FunButtonStyle())
                if let say {
                    Button("Just add it to my calendar") { say("Just add it to my calendar") }
                        .buttonStyle(PlainPlanButtonStyle())
                }
            }
        }
        .sheet(item: $pickingFor) { recipe in
            AddToListSheet(entry: ItemStore.shared.entries.first { $0.id == recipe.id } ?? recipe)
                .environment(ItemStore.shared)
                .presentationDetents([.medium, .large])
        }
        .sheet(item: $makingPlan) { draft in
            NewPlanView(draft: draft)
        }
    }

    /// "Both", "Just study": tap to say it.
    @ViewBuilder
    private var choicesRow: some View {
        if isLatest, let say, !result.choices.isEmpty {
            FlowLayout(spacing: 8) {
                ForEach(result.choices, id: \.self) { choice in
                    Button { say(choice) } label: {
                        Text(choice)
                            .font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(Theme.primarySoft, in: Capsule())
                            .foregroundStyle(Theme.primary)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    /// "When am I free?": up to three times; tapping one adds it there.
    @ViewBuilder
    private func freeTimes(_ free: FreeTimes) -> some View {
        if !free.with.isEmpty {
            FriendTimesView(free: free)
        } else if free.options.isEmpty {
            Text("I couldn't find a free stretch then. Try other days?")
                .font(.footnote)
                .foregroundStyle(Theme.secondaryText)
        } else if let pickedFree {
            Label("Added \(free.title.isEmpty ? "it" : free.title) · "
                  + CaptureMapper.optionLabel(pickedFree, now: Date(), calendar: .current),
                  systemImage: "checkmark.circle.fill")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Theme.primary)
        } else {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(free.options, id: \.self) { start in
                    Button {
                        store.add(CaptureMapper.item(for: free, at: start))
                        pickedFree = start
                        Haptics.success()
                    } label: {
                        HStack {
                            Image(systemName: "clock")
                            Text(CaptureMapper.optionLabel(start, now: Date(), calendar: .current))
                                .font(.subheadline.weight(.semibold))
                            Spacer()
                            Text(free.title.isEmpty ? "Add" : "Add \(free.title)")
                                .font(.footnote)
                                .lineLimit(1)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                        .background(Theme.primarySoft, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .foregroundStyle(Theme.onPrimarySoft)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    /// "Laundry · or: Sat 10:00 AM · Sun 6:00 PM": other free times, one tap to switch.
    @ViewBuilder
    private var otherTimes: some View {
        let picked = (result.created + result.changes.map(\.after)).filter { result.timeOptions[$0.id] != nil }
        ForEach(picked) { item in
            let options = result.timeOptions[item.id] ?? []
            VStack(alignment: .leading, spacing: 6) {
                Text(picked.count > 1 ? "\(item.title): or" : "Or:")
                    .font(.footnote)
                    .foregroundStyle(Theme.secondaryText)
                HStack(spacing: 8) {
                    ForEach(options, id: \.self) { start in
                        let isOn = switched[item.id] == start
                        Button {
                            move(item, to: start)
                        } label: {
                            Text(CaptureMapper.optionLabel(start, now: Date(), calendar: .current))
                                .font(.footnote.weight(.semibold))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(isOn ? Theme.primary : Theme.surfaceSecondary, in: Capsule())
                                .overlay(Capsule().strokeBorder(Theme.outline))
                                .foregroundStyle(isOn ? Theme.onPrimary : Theme.text)
                        }
                        .buttonStyle(.plain)
                        .disabled(isOn)
                    }
                }
            }
        }
    }

    /// A new to-do with no date (49.5): it's in To-dos › Anytime. One tap gives it a day,
    /// or a time when I ask for one. Nothing lands on the calendar by itself.
    @ViewBuilder
    private var whenPicker: some View {
        let asked = result.created.filter { result.whenChoices[$0.id] != nil }
        ForEach(asked) { item in
            let found = answered[item.id].flatMap { $0.hasPrefix("✨") ? $0 : nil }
            VStack(alignment: .leading, spacing: 6) {
                Text(asked.count > 1 ? "\(item.title): in ✅ To-dos › Anytime. Want a day for it?"
                                     : "In ✅ To-dos › Anytime. Want a day for it?")
                    .font(.footnote)
                    .foregroundStyle(Theme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
                FlowLayout(spacing: 8) {
                    whenChip("Today", isOn: answered[item.id] == "Today") {
                        setDay(item, Calendar.current.startOfDay(for: Date()), label: "Today")
                    }
                    whenChip("This weekend", isOn: answered[item.id] == "This weekend") {
                        setWeekend(item)
                    }
                    whenChip(found ?? "✨ Find me a time", isOn: found != nil) {
                        findTime(item)
                    }
                    whenChip("No, anytime", isOn: answered[item.id] == "No, anytime") {
                        answered[item.id] = "No, anytime"
                        Haptics.light()
                    }
                }
            }
        }
    }

    private func whenChip(_ label: String, isOn: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label)
                .font(.footnote.weight(.semibold))
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(isOn ? Theme.primary : Theme.surfaceSecondary, in: Capsule())
                .overlay(Capsule().strokeBorder(Theme.outline))
                .foregroundStyle(isOn ? Theme.onPrimary : Theme.text)
        }
        .buttonStyle(.plain)
        .disabled(isOn)
    }

    /// A day, no time: in To-dos and at the top of that day on the calendar.
    private func setDay(_ item: Item, _ day: Date, label: String) {
        var dated = current(item)
        dated.startAt = day
        dated.endAt = nil
        dated.timePrecision = .day
        dated.partOfDay = nil
        dated.updatedAt = Date()
        store.update(dated)
        answered[item.id] = label
        Haptics.light()
    }

    /// Saturday and Sunday (just Sunday on a Sunday), no time.
    private func setWeekend(_ item: Item, calendar: Calendar = .current) {
        let today = calendar.startOfDay(for: Date())
        let sunday = AddDraft.endOfWeek(from: today, calendar: calendar)
        let saturday = calendar.date(byAdding: .day, value: -1, to: sunday) ?? sunday
        var dated = current(item)
        dated.startAt = max(saturday, today)
        dated.endAt = sunday == today ? nil : sunday
        dated.timePrecision = sunday == today ? .day : .range
        dated.partOfDay = nil
        dated.updatedAt = Date()
        store.update(dated)
        answered[item.id] = "This weekend"
        Haptics.light()
    }

    /// Only now does wait. look for a free time.
    private func findTime(_ item: Item) {
        guard let timed = store.withFoundTime(current(item)), let start = timed.startAt else {
            answered[item.id] = "✨ Nothing free this week"
            return
        }
        store.update(timed)
        answered[item.id] = "✨ " + CaptureMapper.optionLabel(start, now: Date(), calendar: .current)
        Haptics.light()
    }

    /// A place this reply's plans are at that isn't in My places yet (once per place, ever).
    private var tagOffer: PlaceOffer? {
        PlaceOffer.forItems(result.created + result.changes.map(\.after), places: myPlaces)
            .first { !tagged.contains($0.id) && !Offers.answered($0.id) }
    }

    /// A clash I can sort here (31.6): the newest reply, and a free time to move to.
    private struct Clash: Identifiable {
        let note: RealityCheck.Note
        let item: Item
        let times: [Date]
        var id: String { note.id }
    }

    private var clashes: [Clash] {
        guard isLatest, !undone else { return [] }
        let now = Date()
        return result.headsUp.compactMap { note in
            guard note.moveId != nil, note.clashWith != nil, clashDone[note.id] == nil,
                  let item = store.items.first(where: { $0.id == note.moveId }) else { return nil }
            let times = RealityCheck.freeTimes(
                for: item, among: store.itemsWithWork(now: now), hours: store.dayHours(now: now),
                now: now, calendar: .current)
            return times.isEmpty ? nil : Clash(note: note, item: item, times: times)
        }
    }

    /// Under the card: "⚠️ That's when you have “Class” (1–3 PM). What should I do?" and three
    /// big choices: Move to the first free time, Pick another time, Keep both. Then what I did.
    @ViewBuilder
    private func clashSection(_ clashes: [Clash]) -> some View {
        let done = result.headsUp.compactMap { note in clashDone[note.id].map { (note.id, $0) } }
        if !clashes.isEmpty || !done.isEmpty {
            Divider().overlay(Theme.inputBorder)
        }
        ForEach(done, id: \.0) { _, text in
            Text(text)
                .font(.subheadline)
                .foregroundStyle(Theme.secondaryText)
        }
        ForEach(clashes) { clash in
            let now = Date()
            VStack(alignment: .leading, spacing: 8) {
                (Text("⚠️ That's when you have ") + Text(clash.note.clashWith ?? "").bold()
                    + Text(". What should I do?"))
                    .fixedSize(horizontal: false, vertical: true)
                if clashPicking.contains(clash.id) {
                    ForEach(clash.times, id: \.self) { start in
                        clashChoice(icon: "clock", title: CaptureMapper.optionLabel(start, now: now, calendar: .current),
                                    detail: "Free then") {
                            moveClash(clash, to: start, now: now)
                        }
                    }
                } else {
                    clashChoice(icon: "arrow.right",
                                title: "Move \(clash.item.title) to \(CaptureMapper.optionLabel(clash.times[0], now: now, calendar: .current))",
                                detail: "The first free time") {
                        moveClash(clash, to: clash.times[0], now: now)
                    }
                    if clash.times.count > 1 {
                        clashChoice(icon: "clock", title: "Pick another time",
                                    detail: "See \(clash.times.count) open times") {
                            clashPicking.insert(clash.id)
                            Haptics.light()
                        }
                    }
                    clashChoice(icon: "hand.thumbsup", title: "Keep both", detail: "Leave both where they are") {
                        clashDone[clash.id] = "👍 Kept both."
                        Haptics.light()
                    }
                }
            }
        }
    }

    /// A big, full-width choice: icon, title, and a short line under it.
    private func clashChoice(icon: String, title: String, detail: String,
                             action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Theme.primary)
                    .frame(width: 24)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(Theme.text)
                    Text(detail)
                        .font(.caption)
                        .foregroundStyle(Theme.secondaryText)
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
            .background(Theme.background, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.inputBorder))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func moveClash(_ clash: Clash, to start: Date, now: Date) {
        var moved = RealityCheck.moved(clash.item, to: start, calendar: .current)
        moved.updatedAt = now
        store.update(moved)
        clashDone[clash.id] = "✅ Moved \(clash.item.title) to \(CaptureMapper.optionLabel(start, now: now, calendar: .current))."
        Haptics.light()
    }

    /// Moves a picked-time to-do to another of its free times, keeping its length.
    private func move(_ item: Item, to start: Date) {
        var moved = current(item)
        let length = moved.endAt.flatMap { end in moved.startAt.map { end.timeIntervalSince($0) } } ?? 30 * 60
        moved.startAt = start
        moved.endAt = start.addingTimeInterval(length)
        moved.updatedAt = Date()
        store.update(moved)
        switched[item.id] = start
        Haptics.light()
    }

    /// For each plan or to-do this reply added or moved: what my lists have for it.
    private var errandRows: [ErrandRow] {
        let touched = result.created + result.changes
            .filter { $0.kind == .edited || $0.kind == .rescheduled }
            .map(\.after)
        return touched.flatMap { item in
            errands(current(item)).map { ErrandRow(item: item, errands: $0) }
        }
    }

    /// "I picked a free time for Laundry. Tap it to move it."
    private static func pickedLine(_ result: CaptureResult) -> String {
        let count = result.pickedTimes.count
        let names = (result.created + result.changes.map(\.after))
            .filter { result.pickedTimes.contains($0.id) }
            .map(\.title)
        if count == 1, let name = names.first {
            return "I picked a free time for \(name). Tap it to move it."
        }
        return "I picked free times for these \(count). Tap one to move it."
    }

    private static func tag(for kind: CaptureChange.Kind) -> String {
        switch kind {
        case .rescheduled: return "Moved"
        case .edited: return "Updated"
        case .completed: return "Done"
        case .dropped: return "Dropped"
        }
    }

    @ViewBuilder
    private func cards(_ rows: [CardRow]) -> some View {
        if !rows.isEmpty {
            VStack(spacing: 8) {
                ForEach(rows) { row in
                    Button { open(row.item) } label: {
                        ItemCard(item: undone ? row.item : current(row.item), tag: row.tag, change: row.change)
                    }
                    .buttonStyle(.plain)
                    .disabled(undone)
                    // "with Angel" and Angel is my friend: invite him to it.
                    if !undone, row.change?.kind != .completed, row.change?.kind != .dropped,
                       row.item.status != .done, row.item.status != .dropped {
                        ChatFriendInvites(item: current(row.item))
                    }
                }
            }
        }
    }
}

private struct ErrandRow: Identifiable {
    let item: Item
    let errands: PlanLinks.Errands

    var id: String { item.id + errands.id }
}

/// "While you're there · Groceries: conditioner, eggs, milk +2"
private struct ErrandCard: View {
    let row: ErrandRow

    private var isPacking: Bool { row.errands.list.kind == .packing }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            ListIcon(list: row.errands.list, size: 40)
            VStack(alignment: .leading, spacing: 3) {
                Text(isPacking ? "Don't forget to pack" : "While you're there")
                    .font(.subheadline.weight(.semibold))
                Text("\(row.errands.list.name): " + PlanLinks.summary(row.errands.entries, shown: 5))
                    .font(.caption)
                    .foregroundStyle(Theme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 4)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.background, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

/// "📍 Sunday in Brooklyn · on your to-try list   [Go here]"
private struct SuggestionChip: View {
    let suggestion: PlaceSuggestion
    let chosen: Bool
    let choose: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Group {
                if case .emoji(let emoji) = suggestion.list.look {
                    Text(emoji)
                } else {
                    // No icon picked: the circle still needs something, so wait.'s guess.
                    Image(systemName: suggestion.list.symbol)
                }
            }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.primary)
                .frame(width: 32, height: 32)
                .background(Theme.surfaceSecondary, in: Circle())
            VStack(alignment: .leading, spacing: 2) {
                Text(suggestion.entry.text)
                    .font(.subheadline.weight(.semibold))
                Text(suggestion.reason.isEmpty ? suggestion.list.name : suggestion.reason)
                    .font(.caption)
                    .foregroundStyle(Theme.secondaryText)
                    .lineLimit(2)
            }
            Spacer(minLength: 4)
            if chosen {
                Label("Going", systemImage: "checkmark")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(Theme.primary)
            } else {
                Button("Go here", action: choose)
                    .font(.caption.weight(.bold))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Theme.primary, in: Capsule())
                    .foregroundStyle(Theme.onPrimary)
                    .buttonStyle(.plain)
            }
        }
        .padding(10)
        .background(Theme.background, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

/// What one reply did to one list: "Groceries · Added: eggs, conditioner".
private struct ListCardRow: Identifiable {
    let list: ItemList
    /// "Added Candle set to Holiday gifts" (60.1); the list's name when it did several kinds of things.
    var title: String
    let lines: [String]
    let isNew: Bool
    /// A recipe it added with ingredients, for 🛒 Pick groceries (60.2).
    var recipe: ListEntry? = nil

    var id: String { list.id }

    static func rows(for result: CaptureResult) -> [ListCardRow] {
        let newIds = Set(result.newLists.map(\.id))
        var order: [String] = []
        var byList: [String: (list: ItemList, changes: [ListChange])] = [:]
        for change in result.listChanges {
            if byList[change.list.id] == nil {
                order.append(change.list.id)
                byList[change.list.id] = (change.list, [])
            }
            byList[change.list.id]?.changes.append(change)
        }
        return order.compactMap { id in
            guard let group = byList[id] else { return nil }
            let changes = group.changes
            let name = group.list.name
            let recipe = group.list.features.recipe
                ? changes.first { $0.kind == .added && !($0.after.ingredients ?? []).isEmpty }?.after : nil
            let isNew = newIds.contains(id)
            // One thing, or only adds: say it the way it reads (60.1).
            if changes.count == 1, let only = changes.first, only.kind == .added || only.kind == .updated {
                let verb = only.kind == .added ? "Added \(only.after.text) to" : "Updated \(only.after.text) on"
                let line = ListFill.summary(only)
                return ListCardRow(list: group.list, title: "\(verb) \(name)", lines: line.isEmpty ? [] : [line],
                                   isNew: isNew, recipe: recipe)
            }
            if changes.allSatisfy({ $0.kind == .added }) {
                let quantity = group.list.features.quantity
                let texts = changes.map { ListItems.title($0.after, quantity: quantity) }
                return ListCardRow(list: group.list, title: "Added \(changes.count) to \(name)",
                                   lines: [texts.joined(separator: " · ")], isNew: isNew, recipe: recipe)
            }
            var lines: [String] = []
            for (kind, label) in [(ListChange.Kind.added, "Added"), (.updated, "Updated"), (.loved, "♥ Loved"), (.checked, "Checked off"), (.removed, "Removed")] {
                let texts = changes.filter { $0.kind == kind }.map { change in
                    change.after.store.map { "\(change.after.text) (\($0))" } ?? change.after.text
                }
                if !texts.isEmpty { lines.append("\(label): " + texts.joined(separator: ", ")) }
            }
            return ListCardRow(list: group.list, title: name, lines: lines, isNew: isNew, recipe: recipe)
        }
    }
}

private struct ListCard: View {
    let row: ListCardRow

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            ListIcon(list: row.list, size: 40)
            VStack(alignment: .leading, spacing: 3) {
                Text(row.title)
                    .font(.subheadline.weight(.semibold))
                    .fixedSize(horizontal: false, vertical: true)
                ForEach(row.lines, id: \.self) { line in
                    Text(line)
                        .font(.caption)
                        .foregroundStyle(Theme.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 4)
            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(Theme.secondaryText)
                .padding(.top, 4)
            Text(row.isNew ? "New list" : "List")
                .font(.caption2.weight(.bold))
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Theme.primarySoft, in: Capsule())
                .foregroundStyle(Theme.primary)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.background, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

/// One item inside a reply: date tile, title, when and where, and what happened.
struct ItemCard: View {
    let item: Item
    let tag: String?
    let change: CaptureChange?

    private var finished: Bool { change?.kind == .completed || change?.kind == .dropped }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                leading
                VStack(alignment: .leading, spacing: 3) {
                    Text(item.title)
                        .font(.subheadline.weight(.semibold))
                        .strikethrough(finished)
                        .lineLimit(2)
                    if let detail {
                        Text(detail)
                            .font(.caption)
                            .foregroundStyle(Theme.secondaryText)
                            .lineLimit(2)
                    }
                }
                Spacer(minLength: 4)
                if let tag {
                    Text(tag)
                        .font(.caption2.weight(.bold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Theme.primarySoft, in: Capsule())
                        .foregroundStyle(Theme.primary)
                }
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            // A place I picked (or linked): show where.
            if let place = item.place, !finished {
                PlaceMapPreview(place: place, height: 110)
            }
        }
        .background(Theme.background)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .contentShape(Rectangle())
    }

    @ViewBuilder
    private var leading: some View {
        if let start = item.startAt, item.timePrecision != .none {
            VStack(spacing: 0) {
                Text(start.formatted(.dateTime.month(.abbreviated)).uppercased())
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(Theme.primary)
                Text(start.formatted(.dateTime.day()))
                    .font(.headline)
                    .monospacedDigit()
            }
            .frame(width: 42, height: 44)
            .background(Theme.surfaceSecondary, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        } else {
            Image(systemName: icon)
                .font(.body.weight(.semibold))
                .foregroundStyle(Theme.primary)
                .frame(width: 42, height: 44)
                .background(Theme.surfaceSecondary, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
    }

    /// "Sat 11:00 AM → Sun 12:00 PM", or "7:30 PM · 📍 Body & Pole · with Mia".
    private var detail: String? {
        let now = Date()
        if let change, change.kind == .rescheduled {
            let before = ItemFormat.timeLabel(for: change.before, now: now, showsDay: true) ?? "No date"
            let after = ItemFormat.timeLabel(for: item, now: now, showsDay: true) ?? "No date"
            return "\(before) → \(after)"
        }
        if let change, change.kind == .edited, change.before.title != change.after.title {
            return "Was \u{201C}\(change.before.title)\u{201D}"
        }
        var parts: [String] = []
        if let time = ItemFormat.timeLabel(for: item, now: now, showsDay: true) { parts.append(time) }
        if let place = item.location { parts.append("📍 \(place)") }
        if let people = item.people, !people.isEmpty { parts.append("with \(people.joined(separator: ", "))") }
        if let who = item.waitingOn { parts.append("waiting on \(who)") }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private var icon: String {
        switch item.kind {
        case .plan: return item.firmness == .locked ? "lock.fill" : "calendar"
        case .task: return "checkmark.circle"
        case .loop: return "hourglass"
        case .money: return "dollarsign.circle"
        case .recurring: return "arrow.triangle.2.circlepath"
        }
    }
}
