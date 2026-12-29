import SwiftUI

/// Add or edit an item. Built for speed: type, glance at the guessed chips, hit Save.
struct ItemEditorView: View {
    enum Target: Identifiable {
        case new
        /// New, already on a day (from the calendar).
        case newOn(Date)
        /// New plan at a time (tapping an empty hour in the Week / 3-Day view).
        /// `minutes`: how long, when I drew it by dragging.
        case newAt(Date, minutes: Int? = nil)
        /// New, starting from text I already typed (capture without AI).
        /// `keepPrivate`: I chose "Don't send to AI", so the item stays away from it.
        case newWithText(String, keepPrivate: Bool)
        case edit(Item)

        var id: String {
            switch self {
            case .new: return "new"
            case .newOn(let day): return "new-\(day.timeIntervalSince1970)"
            case .newAt(let moment, let minutes): return "new-at-\(moment.timeIntervalSince1970)-\(minutes ?? 0)"
            case .newWithText(let text, _): return "new-text-\(text.hashValue)"
            case .edit(let item): return item.id
            }
        }
    }

    /// Chips I've tapped myself. Guesses never overwrite these.
    private enum Field: Hashable { case when, kind, importance, firmness, area }

    let target: Target
    /// Opened from a later date of a repeat on the calendar: that date.
    let occurrence: Date?

    @Environment(ItemStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @FocusState private var titleFocused: Bool

    @State private var title: String
    @State private var when: WhenSelection
    @State private var kind: Item.Kind
    @State private var importance: Item.Importance
    @State private var firmness: Item.Firmness
    @State private var waitingOn: String
    @State private var note: String
    @State private var location: String
    @State private var place: Place?
    /// Pick from a list: the list thing the place came from, linked on save.
    @State private var pickedEntry: ListEntry?
    @State private var picksFromList = false
    /// Linked: picked here, written on Save (never before, so Cancel leaves nothing behind).
    @State private var linkDraft = LinkDraft()
    /// Something new gets its id now, so its Linked section can point at it before it's saved.
    @State private var draftId: String
    /// "Remind me when I'm here": tags the place on save.
    @State private var remindHere = false
    @State private var myPlaces = MyPlaces.load()
    /// Names, comma-separated while editing: "Maya, Leo".
    @State private var people: [String]
    /// Reminders I picked for this one; nil = from how I plan.
    @State private var reminderChoice: ReminderChoice?
    @State private var keepReminding: Int?
    /// Friends picked in People: invited when I save.
    @State private var invitees: [Friends.Friend] = []
    @State private var inviteProblem: String?
    @State private var repeatOption: RepeatOption
    /// Weekly: which days (1 = Sunday … 7 = Saturday). Empty: the day it's on.
    @State private var repeatDays: Set<Int>
    /// When the repeat stops: never unless I say.
    @State private var repeatEnd: RepeatEnd
    @State private var repeatEndDate: Date
    @State private var repeatTimes = 10
    /// "Easier to just say it?" at the bottom of a new one, till I close it.
    @AppStorage("editorSayItTipClosed") private var sayItTipClosed = false
    /// A New form I didn't finish last time (A1): offered at the top, until I pick.
    @State private var unfinished: NewDraft?
    /// What I typed that the phone couldn't work out without the AI (C8), said at the top.
    private var unreadNote: String? {
        guard case .newWithText(let text, _) = target else { return nil }
        return NoAIHints.sentence(NoAIHints.unread(text))
    }
    /// The chat, over this editor ("Talk" / "Snap a pic").
    @State private var chatStart: CaptureView.Start?
    @State private var itemsBeforeChat = 0
    /// Custom repeat: every N days / weeks / months / years.
    @State private var customEvery: Int
    @State private var customUnit: RepeatRule.Unit
    /// More options (all day, more than one day, custom repeat): open when this
    /// item already uses one of them.
    @State private var showsMore: Bool
    /// School, work or personal (the default).
    @State private var area: Item.Area
    /// A real deadline ("due Sunday 11:59 PM"), for to-dos.
    @State private var hasDue: Bool
    @State private var dueAt: Date
    @State private var touched: Set<Field> = []
    /// "You've moved it 3 times…" before saving a new day or time.
    @State private var moveAsk: MoveAgainAsk?
    /// "You have Work then. Add it anyway?" (not for messy planners: the note is enough).
    @State private var workAsk: WorkAsk?

    struct WorkAsk: Identifiable {
        let id = UUID()
        let item: Item
        let block: Schedules.Block
    }
    /// Opening something I have shows its details first; Edit switches to the form.
    @State private var showsDetails: Bool
    /// The details' height, so the sheet fits them instead of leaving empty space.
    @State private var detailsHeight: CGFloat
    @State private var detent: PresentationDetent = .large

    private static let kindOptions: [Item.Kind] = [.task, .plan, .loop, .money]

    init(target: Target, occurrence: Date? = nil) {
        self.target = target
        self.occurrence = occurrence
        let item: Item? = {
            if case .edit(let item) = target { return item }
            return nil
        }()
        _draftId = State(initialValue: item?.id ?? UUID().uuidString)
        if case .newWithText(let text, _) = target {
            _title = State(initialValue: text)
        } else {
            _title = State(initialValue: item?.title ?? "")
        }
        if case .newOn(let day) = target {
            _when = State(initialValue: WhenSelection(kind: .custom, date: day, mode: .allDay))
            _touched = State(initialValue: [.when])  // I picked the day: guesses leave it alone
        } else if case .newAt(let moment, let minutes) = target {
            _when = State(initialValue: WhenSelection(kind: .custom, date: moment, mode: .exact, duration: minutes))
            _touched = State(initialValue: [.when, .kind])
        } else {
            _when = State(initialValue: item.map(WhenSelection.from) ?? WhenSelection())
        }
        if case .newAt = target {
            _kind = State(initialValue: .plan)
        } else {
            _kind = State(initialValue: item?.kind ?? .task)
        }
        _importance = State(initialValue: item?.importance ?? .nice)
        _firmness = State(initialValue: item?.firmness ?? .flexible)
        _waitingOn = State(initialValue: item?.waitingOn ?? "")
        _note = State(initialValue: item?.note ?? "")
        _location = State(initialValue: item?.location ?? "")
        _place = State(initialValue: item?.place)
        _people = State(initialValue: item?.people ?? [])
        _reminderChoice = State(initialValue: item?.reminders)
        _keepReminding = State(initialValue: item?.keepReminding)
        _repeatOption = State(initialValue: RepeatOption.from(item?.repeatRule, start: item?.startAt))
        _repeatDays = State(initialValue: Set(item?.repeatRule?.weekdays ?? []))
        _repeatEnd = State(initialValue: item?.repeatRule?.until == nil ? .never : .onDate)
        _customEvery = State(initialValue: max(item?.repeatRule?.every ?? 1, 1))
        _customUnit = State(initialValue: item?.repeatRule?.unit ?? .week)
        _showsMore = State(initialValue: item.map(Self.usesMoreOptions) ?? false)
        _repeatEndDate = State(initialValue: item?.repeatRule?.until ?? Self.inThreeMonths(from: item?.startAt))
        // New while Home shows only school (or work): it's probably for that.
        let shownArea = Areas.enabled
            ? Item.Area(rawValue: UserDefaults.standard.string(forKey: AreaFilter.storageKey) ?? "") : nil
        _area = State(initialValue: item.map { $0.area ?? .personal } ?? shownArea ?? .personal)
        _hasDue = State(initialValue: item?.dueAt != nil)
        _dueAt = State(initialValue: item?.dueAt ?? Self.defaultDue())
        _showsDetails = State(initialValue: item != nil)
        // A first guess until they're measured: taller with a map.
        let guess: CGFloat = item?.place != nil ? 720 : 520
        _detailsHeight = State(initialValue: guess)
        _detent = State(initialValue: item != nil ? .height(guess) : .large)
    }

    /// The form, filled from the item as it is now (it may have changed since opening).
    private func fill(from item: Item) {
        title = item.title
        when = WhenSelection.from(item)
        kind = item.kind
        importance = item.importance
        firmness = item.firmness
        waitingOn = item.waitingOn ?? ""
        note = item.note ?? ""
        location = item.location ?? ""
        place = item.place
        people = item.people ?? []
        reminderChoice = item.reminders
        keepReminding = item.keepReminding
        repeatOption = RepeatOption.from(item.repeatRule, start: item.startAt)
        repeatDays = Set(item.repeatRule?.weekdays ?? [])
        repeatEnd = item.repeatRule?.until == nil ? .never : .onDate
        repeatEndDate = item.repeatRule?.until ?? Self.inThreeMonths(from: item.startAt)
        customEvery = max(item.repeatRule?.every ?? 1, 1)
        customUnit = item.repeatRule?.unit ?? .week
        showsMore = Self.usesMoreOptions(item)
        area = item.area ?? .personal
        hasDue = item.dueAt != nil
        dueAt = item.dueAt ?? Self.defaultDue()
        touched = []
    }

    /// The item behind `.edit`, as it is in the store now.
    private var editedItem: Item? {
        guard case .edit(let item) = target else { return nil }
        return store.items.first { $0.id == item.id } ?? item
    }

    private var isNew: Bool {
        if case .edit = target { return false }
        return true
    }

    /// New items get a cleaned-up title: no filler, and no time words when the
    /// When chips were filled in from them.
    private var savedTitle: String {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard isNew else { return trimmed }
        let timeFromText = !touched.contains(.when) && when.kind != .none
        return TitleCleanup.clean(trimmed, removingTime: timeFromText)
    }

    private var canSave: Bool {
        !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        Group {
            if showsDetails, case .edit(let item) = target {
                ItemDetailView(
                    itemId: item.id, fallback: item, occurrence: occurrence,
                    onEdit: {
                        if let editedItem { fill(from: editedItem) }
                        showsDetails = false
                    },
                    onHeight: { height in
                        let fitted = min(max(height.rounded(), 380), 900)
                        if abs(fitted - detailsHeight) > 4 { detailsHeight = fitted }
                    })
            } else {
                editor
            }
        }
        .presentationDetents(detents, selection: $detent)
        .presentationDragIndicator(showsDetails && !isNew ? .visible : .automatic)
        .onChange(of: detailsHeight) { _, height in
            if showsDetails, detent != .large { detent = .height(height) }
        }
        .onChange(of: showsDetails) { _, on in
            detent = on ? .height(detailsHeight) : .large
        }
    }

    /// Details: as tall as they are (drag up for full). The editor: full height.
    private var detents: Set<PresentationDetent> {
        showsDetails && !isNew ? [.height(detailsHeight), .large] : [.large]
    }

    private var editor: some View {
        NavigationStack {
            Form {
                if let unfinished {
                    Section {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("You were still working on “\(unfinished.title)”. Finish it?")
                                .font(.subheadline.weight(.semibold))
                            HStack(spacing: 16) {
                                Button("Finish it") {
                                    title = unfinished.title
                                    if note.isEmpty { note = unfinished.note }
                                    self.unfinished = nil
                                }
                                Button("No thanks") {
                                    NewDraft.clear()
                                    self.unfinished = nil
                                }
                                .foregroundStyle(Theme.secondaryText)
                            }
                            .font(.subheadline.weight(.semibold))
                            .buttonStyle(.borderless)
                        }
                        .padding(.vertical, 2)
                    }
                }
                if let unreadNote {
                    Section {
                        Label(unreadNote, systemImage: "questionmark.bubble")
                            .font(.footnote)
                            .foregroundStyle(Theme.text)
                    } footer: {
                        if !AIConsent.given {
                            Text(brand: "With wait.'s AI chat on, it sorts out repeats and exceptions like this for you (Settings › Chat & AI).")
                        }
                    }
                }
                Section {
                    TextField("What are we doing?", text: $title)
                        .font(.title3)
                        .focused($titleFocused)
                        .submitLabel(.done)
                        .onSubmit { if canSave { save() } }
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            menuChip(Self.kindOptions, $kind, Self.kindLabel, .kind)
                            menuChip(Item.Importance.allCases, $importance, Self.importanceLabel, .importance,
                                     detail: Self.importanceDetail)
                            if kind == .plan {
                                menuChip(Item.Firmness.allCases, $firmness, Self.firmnessLabel, .firmness,
                                         detail: Self.firmnessDetail)
                            }
                            if Areas.enabled {
                                menuChip(Item.Area.allCases, $area, \.title, .area)
                            }
                        }
                        .padding(.vertical, 2)
                    }
                    if kind == .loop {
                        TextField("Waiting on who or what?", text: $waitingOn)
                    }
                } footer: {
                    if isNew, canSave, savedTitle != title.trimmingCharacters(in: .whitespacesAndNewlines) {
                        Text("Saves as \u{201C}\(savedTitle)\u{201D}")
                    }
                }

                let headsUp = headsUpNotes
                Section {
                    whenControls
                    Picker("Repeat", selection: $repeatOption) {
                        ForEach(repeatOptions, id: \.self) { option in
                            Text(repeatLabel(option)).tag(option)
                        }
                    }
                    if repeatOption == .weekly || repeatOption == .everyTwoWeeks {
                        WeekdayChips(selection: $repeatDays)
                    }
                    if repeatOption != .never {
                        repeatEndControls
                    }
                    Button {
                        withAnimation(.snappy) { showsMore.toggle() }
                    } label: {
                        HStack(spacing: 6) {
                            Text("More options")
                            Image(systemName: showsMore ? "chevron.up" : "chevron.down")
                                .font(.footnote.weight(.semibold))
                        }
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                    }
                    .accessibilityHint("All day, more than one day, custom repeat")
                } header: {
                    Text("When")
                } footer: {
                    VStack(alignment: .leading, spacing: 6) {
                        if let rule = repeatRule(start: draftStart) {
                            Text("\(Repeats.describe(rule, start: draftStart, calendar: .current)). "
                                 + "Finishing or skipping one brings the next.")
                        }
                        if !headsUp.isEmpty {
                            HeadsUp(notes: headsUp)
                        }
                    }
                    .padding(.top, 4)
                }

                if showsMore {
                    moreOptions
                }

                if kind == .task {
                    Section {
                        Toggle("Has a due date", isOn: $hasDue.animation())
                        if hasDue {
                            DatePicker("Due", selection: $dueAt, displayedComponents: [.date, .hourAndMinute])
                        }
                    } footer: {
                        Text(hasDue
                             ? "It shows in Due soon. Open it to book work sessions before it's due."
                             : "For things you turn in: homework, a work project. Not for the gym or chores.")
                    }
                }

                if when.kind != .none {
                    remindersSection
                }

                Section {
                    PlaceField(prompt: "Where? (optional)", text: $location, place: $place)
                    Button {
                        picksFromList = true
                    } label: {
                        Label("Pick from a list", systemImage: "list.bullet")
                            .foregroundStyle(Theme.primary)
                    }
                    .sheet(isPresented: $picksFromList) {
                        ListEntryPicker { entry in
                            pickedEntry = entry
                            place = entry.place
                            location = Self.placeText(entry)
                        }
                        .environment(store)
                    }
                    if let place {
                        PlaceMapPreview(place: place, height: 140)
                            .listRowInsets(EdgeInsets())
                        if canTagHere(place) {
                            Toggle("Remind me when I'm here", isOn: $remindHere)
                        }
                    }
                } header: {
                    Label("Location", systemImage: "mappin.and.ellipse")
                } footer: {
                    if remindHere && place.map(canTagHere) == true {
                        Text(brand: "When you get there, wait. reminds you. It never checks it off for you.")
                    }
                }

                Section {
                    LinkedDraftCard(screen: .item(draftId), draft: $linkDraft, item: linkingItem,
                                    name: canSave ? savedTitle : nil)
                }
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())

                Section {
                    PeopleField(names: $people, invitees: $invitees, members: sharedMembers, canInvite: canInvite)
                } header: {
                    Label("People", systemImage: "person.2")
                } footer: {
                    if !invitees.isEmpty {
                        Text("They get an invite when you save. Only this plan is shared.")
                    } else if !canInvite && Friends.shared.isAvailable && !Friends.shared.friends.isEmpty {
                        Text("To invite a friend, give it a day and no repeat.")
                    }
                }

                Section("Note") {
                    TextField("Phone, email, link, price… (optional)", text: $note, axis: .vertical)
                }

                let links = DetailLinks.find(location: location, note: note, place: place)
                if !links.isEmpty {
                    Section {
                        ForEach(links) { link in
                            DetailLinkRow(link: link)
                        }
                    }
                }

                if case .edit(let item) = target {
                    Section {
                        Button(store.isShared(item.id) ? "Cancel it for everyone" : "Delete", role: .destructive) {
                            store.delete(item)
                            dismiss()
                        }
                    } footer: {
                        if store.isShared(item.id) {
                            Text("It's shared: everyone on it sees it cancelled. To just leave it, use “I can't make it anymore” in its details.")
                        }
                    }
                }

                if isNew && !sayItTipClosed {
                    sayItTip
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle(isNew ? "New" : "Edit")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        // Editing something I have: back to its details.
                        linkDraft = LinkDraft()
                        if isNew { NewDraft.clear() }
                        if isNew { dismiss() } else { showsDetails = true }
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                        .fontWeight(.semibold)
                        .disabled(!canSave)
                }
            }
            .onAppear {
                if isNew { titleFocused = true }
                if case .newWithText = target { applyGuess(title) }
                // Opened New with nothing typed: offer the one I didn't finish (A1).
                if isNew, unfinished == nil, title.trimmingCharacters(in: .whitespaces).isEmpty,
                   let draft = NewDraft.recent() {
                    unfinished = draft
                }
            }
            .onChange(of: title) { _, newTitle in
                if isNew { applyGuess(newTitle) }
                // Kept as I type, so a call or closing the app loses nothing (A1).
                if isNew, !newTitle.trimmingCharacters(in: .whitespaces).isEmpty {
                    unfinished = nil
                    NewDraft.keep(title: newTitle, note: note)
                }
            }
            .onChange(of: note) { _, newNote in
                if isNew, !title.trimmingCharacters(in: .whitespaces).isEmpty { NewDraft.keep(title: title, note: newNote) }
            }
            .askBeforeMovingAgain($moveAsk, store: store) { dismiss() }
            .sheet(isPresented: Binding(get: { chatStart != nil }, set: { if !$0 { chatStart = nil } }),
                   onDismiss: {
                       // Said it instead: wait. added it, so this editor is done.
                       if store.items.count > itemsBeforeChat {
                           if isNew { NewDraft.clear() }
                           dismiss()
                       }
                   }) {
                CaptureView(start: chatStart ?? .typing)
                    .environment(store)
            }
            .confirmationDialog(
                workAsk.map { "You have \($0.block.name) then (\(Schedules.clock(minutesOf($0.block.start), minutesOf($0.block.end))))." } ?? "",
                isPresented: Binding(get: { workAsk != nil }, set: { if !$0 { workAsk = nil } }),
                titleVisibility: .visible, presenting: workAsk
            ) { ask in
                Button(isNew ? "Add it anyway" : "Keep it then") { proceed(ask.item) }
                Button("Pick another time", role: .cancel) {}
            }
            .alert("Hmm", isPresented: Binding(get: { inviteProblem != nil }, set: { if !$0 { inviteProblem = nil } })) {
                Button("OK", role: .cancel) {
                    // It's saved either way: invite again from its details.
                    invitees = []
                    finish()
                }
            } message: {
                Text(inviteProblem ?? "")
            }
        }
        .tint(Theme.primary)
        .onChange(of: repeatOption) { old, new in
            // Custom starts from what was picked ("every week" → every 1 week), under More options.
            guard new == .custom, old != .custom else { return }
            if let rule = openRepeatRule(start: draftStart, option: old) {
                customEvery = max(rule.every, 1)
                customUnit = rule.unit
                if let days = rule.weekdays { repeatDays = Set(days) }
            }
            withAnimation(.snappy) { showsMore = true }
        }
    }

    /// The chat can't be reached from here (this sheet covers it), so a new one
    /// offers it at the bottom, once, till I close it.
    private var sayItTip: some View {
        Section {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: "waveform")
                        .font(.title3)
                        .foregroundStyle(Theme.onPrimary)
                        .frame(width: 40, height: 40)
                        .background(Theme.primary, in: RoundedRectangle(cornerRadius: 10))
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Easier to just say it? 🎙")
                            .font(.body.weight(.semibold))
                        Text(brand: "Talk, or snap a pic of a flyer or a text, and wait. fills it in.")
                            .font(.footnote)
                            .foregroundStyle(Theme.secondaryText)
                    }
                    Spacer(minLength: 0)
                    Button {
                        withAnimation { sayItTipClosed = true }
                    } label: {
                        Image(systemName: "xmark")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(Theme.secondaryText)
                            .frame(width: 28, height: 28)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Close this tip")
                }
                HStack(spacing: 8) {
                    Button { openChat(.voice) } label: {
                        Label("Talk", systemImage: "mic.fill").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    Button { openChat(.photos) } label: {
                        Label("Snap a pic", systemImage: "camera.fill").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                }
                .font(.subheadline.weight(.semibold))
            }
            .padding(.vertical, 4)
        }
    }

    private func openChat(_ start: CaptureView.Start) {
        itemsBeforeChat = store.items.count
        chatStart = start
    }

    /// Nothing set: quick picks. Set: just the answers, each with ⊗ to clear it,
    /// and only what's still missing on offer.
    @ViewBuilder
    private var whenControls: some View {
        if when.kind == .none {
            ChipPicker(options: WhenSelection.quickPicks, selection: $when.kind, label: \.label) {
                touched.insert(.when)
            }
        } else {
            LabeledContent(when.rangeEnd == nil ? "Day" : "Starts") {
                HStack(spacing: 6) {
                    if when.kind == .weekend {
                        Text("This weekend").foregroundStyle(Theme.secondaryText)
                    } else {
                        DatePicker("Day", selection: dayBinding, displayedComponents: .date)
                            .labelsHidden()
                    }
                    clearButton("Clear the day") { when = WhenSelection() }
                }
            }
            if when.kind != .weekend && when.rangeEnd == nil {
                if when.shownMode == .exact {
                    LabeledContent("Time") {
                        HStack(spacing: 6) {
                            DatePicker("Time", selection: $when.date, displayedComponents: .hourAndMinute)
                                .labelsHidden()
                            clearButton("Clear the time") {
                                when.mode = .allDay
                                when.duration = nil
                            }
                        }
                    }
                    endControls
                } else {
                    Picker("Time", selection: modeBinding) {
                        ForEach(WhenSelection.Mode.all, id: \.self) { mode in
                            Text(Self.modeLabel(mode)).tag(mode)
                        }
                    }
                    .pickerStyle(.menu)
                }
            }
        }
    }

    /// When it ends: "Add" (a menu of lengths) till it has one, then the end time.
    @ViewBuilder
    private var endControls: some View {
        if let duration = when.duration {
            LabeledContent("Ends") {
                HStack(spacing: 6) {
                    DatePicker("Ends", selection: endTime, in: when.date.addingTimeInterval(5 * 60)...,
                               displayedComponents: .hourAndMinute)
                        .labelsHidden()
                    clearButton("No end time") { when.duration = nil }
                }
            }
            Text(WhenSelection.lengthLabel(duration))
                .font(.footnote)
                .foregroundStyle(Theme.secondaryText)
                .frame(maxWidth: .infinity, alignment: .trailing)
        } else {
            LabeledContent("Ends") {
                Menu {
                    ForEach(WhenSelection.quickLengths, id: \.self) { minutes in
                        Button(WhenSelection.lengthLabel(minutes)) { when.duration = minutes }
                    }
                    Button { when.duration = 60 } label: {
                        Label("Pick an end time…", systemImage: "clock")
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text("Add")
                        Image(systemName: "chevron.up.chevron.down").font(.caption2)
                    }
                    .foregroundStyle(Theme.primary)
                }
            }
        }
    }

    private func clearButton(_ label: String, _ clear: @escaping () -> Void) -> some View {
        Button {
            withAnimation(.snappy) { clear() }
            touched.insert(.when)
        } label: {
            Image(systemName: "xmark.circle.fill")
                .font(.body)
                .foregroundStyle(Theme.secondaryText.opacity(0.7))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    /// The day, from whichever quick pick; changing it makes it a picked day.
    private var dayBinding: Binding<Date> {
        Binding(
            get: { draftStart ?? Date() },
            set: { day in
                touched.insert(.when)
                when = when.pinned(now: Date(), calendar: .current)
                let calendar = Calendar.current
                let time = calendar.dateComponents([.hour, .minute], from: when.date)
                when.date = calendar.date(bySettingHour: time.hour ?? 0, minute: time.minute ?? 0, second: 0,
                                          of: day) ?? day
            })
    }

    /// Any time / morning / afternoon / evening / a set time.
    private var modeBinding: Binding<WhenSelection.Mode> {
        Binding(
            get: { when.shownMode },
            set: { mode in
                touched.insert(.when)
                when = when.pinned(now: Date(), calendar: .current)
                when.mode = mode
                if mode == .exact {
                    let calendar = Calendar.current
                    when.date = WhenSelection.firstTime(on: calendar.startOfDay(for: when.date), now: Date(),
                                                        calendar: calendar)
                }
            })
    }

    private static func modeLabel(_ mode: WhenSelection.Mode) -> String {
        switch mode {
        case .allDay: return "Any time"
        case .part(let part):
            switch part {
            case .morning: return "🌅 Morning"
            case .afternoon: return "☀️ Afternoon"
            case .evening: return "🌙 Evening"
            case .night: return "🌌 Night"
            }
        case .exact: return "🕐 Set a time…"
        }
    }

    /// The extras most things don't need: all day, more than one day, custom repeat.
    private var moreOptions: some View {
        Section {
            Toggle("All day", isOn: allDay)
                .disabled(when.rangeEnd != nil)  // more than one day is all day
            Toggle("Lasts more than one day", isOn: multiDay)
            if let end = when.rangeEnd {
                DatePicker("Ends on", selection: Binding(get: { end }, set: { when.rangeEnd = $0 }),
                           in: Self.dayAfter(when.date)..., displayedComponents: .date)
            }
            Toggle("Custom repeat", isOn: customRepeat)
            if repeatOption == .custom {
                Stepper(value: $customEvery, in: 1...99) {
                    Text(customEveryLabel)
                }
                Picker("Repeats by", selection: $customUnit) {
                    ForEach(RepeatRule.Unit.allCases, id: \.self) { unit in
                        Text(RepeatOption.unitName(unit, count: 2).capitalized).tag(unit)
                    }
                }
                .pickerStyle(.segmented)
                if customUnit == .week {
                    WeekdayChips(selection: $repeatDays)
                }
            }
        } header: {
            Text("More options")
        }
    }

    /// "Every week", "Every 3 days".
    private var customEveryLabel: String {
        let unit = RepeatOption.unitName(customUnit, count: customEvery)
        return customEvery == 1 ? "Every \(unit)" : "Every \(customEvery) \(unit)"
    }

    /// On: a picked day with no set time.
    private var allDay: Binding<Bool> {
        Binding(
            get: { when.rangeEnd != nil
                   || (when.kind != .none && when.mode == .allDay && ![.tonight, .weekend].contains(when.kind)) },
            set: { on in
                pickDay()
                when.mode = on ? .allDay : .exact
                let calendar = Calendar.current
                if !on, calendar.startOfDay(for: when.date) == when.date {
                    // Was just a day: start at 9 rather than midnight.
                    when.date = calendar.date(bySettingHour: 9, minute: 0, second: 0, of: when.date) ?? when.date
                }
            })
    }

    /// On: from one day to another (a trip, a conference).
    private var multiDay: Binding<Bool> {
        Binding(
            get: { when.rangeEnd != nil },
            set: { on in
                pickDay()
                when.rangeEnd = on ? Self.dayAfter(when.date) : nil
            })
    }

    private var customRepeat: Binding<Bool> {
        Binding(
            get: { repeatOption == .custom },
            set: { on in
                repeatOption = on ? .custom : .never
            })
    }

    /// The When as a picked day, keeping the day it's on now.
    private func pickDay() {
        touched.insert(.when)
        guard when.kind != .custom else { return }
        let start = when.kind == .none ? Calendar.current.startOfDay(for: Date()) : (draftStart ?? Date())
        when = WhenSelection(kind: .custom, date: start, mode: .allDay)
    }

    private static func dayAfter(_ date: Date) -> Date {
        let calendar = Calendar.current
        return calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: date)) ?? date
    }

    /// Already uses something under More options: open them.
    private static func usesMoreOptions(_ item: Item) -> Bool {
        item.timePrecision == .range || RepeatOption.from(item.repeatRule, start: item.startAt) == .custom
    }

    /// The end time, as a length from the start.
    private var endTime: Binding<Date> {
        Binding(
            get: { when.date.addingTimeInterval(TimeInterval((when.duration ?? 60) * 60)) },
            set: { end in when.duration = max(Int((end.timeIntervalSince(when.date) / 60).rounded()), 5) })
    }

    @ViewBuilder
    private var repeatEndControls: some View {
        Picker("Stops", selection: $repeatEnd) {
            ForEach(RepeatEnd.choices, id: \.self) { Text($0.label).tag($0) }
        }
        if repeatEnd == .onDate {
            DatePicker("Last day", selection: $repeatEndDate, in: (draftStart ?? Date())..., displayedComponents: .date)
        } else if repeatEnd == .afterTimes {
            Stepper("\(repeatTimes) times", value: $repeatTimes, in: 2...365)
        }
    }

    /// Three months from the start (or today): a first guess for a last day.
    private static func inThreeMonths(from start: Date?) -> Date {
        Calendar.current.date(byAdding: .month, value: 3, to: start ?? Date()) ?? Date()
    }

    /// This one as it is on screen so far: Linked uses its kind and day.
    private var linkingItem: Item {
        var draft: Item
        if case .edit(let existing) = target { draft = existing } else { draft = Item(title: "") }
        draft.id = draftId
        draft.title = canSave ? savedTitle : ""
        draft.kind = kind
        when.apply(to: &draft, now: Date(), calendar: .current)
        return draft
    }

    /// Heads-up lines for this item as it would be saved: overlaps, trips, a packed day.
    private var headsUpNotes: [RealityCheck.Note] {
        guard when.kind != .none else { return [] }
        var draft: Item
        if case .edit(let existing) = target { draft = existing } else { draft = Item(title: "") }
        draft.title = canSave ? savedTitle : "This"
        draft.kind = kind
        when.apply(to: &draft, now: Date(), calendar: .current)
        draft.area = area == .personal ? nil : area
        return RealityCheck.notes(for: [draft], among: store.items, hours: store.dayHours(),
                                  schedules: store.schedules, planning: SetupAnswers.current().planning,
                                  now: Date(), calendar: .current)
    }

    // MARK: - Actions

    private func applyGuess(_ text: String) {
        let guess = QuickGuess.guess(text)
        if !touched.contains(.when) { when = guess.when ?? WhenSelection() }
        if !touched.contains(.kind) { kind = guess.kind ?? .task }
        if !touched.contains(.importance) { importance = guess.importance ?? .nice }
        if !touched.contains(.firmness) { firmness = guess.firmness ?? .flexible }
    }

    /// The place isn't tagged yet, and there's room to tag it.
    private func canTagHere(_ spot: Place) -> Bool {
        let name = location.trimmingCharacters(in: .whitespacesAndNewlines)
        return !name.isEmpty && myPlaces.count < MyPlace.limit
            && MyPlaces.tagged(near: spot, named: name, in: myPlaces) == nil
    }

    private func save() {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        var item: Item
        switch target {
        case .new, .newOn, .newAt:
            item = Item(title: trimmed)
            item.id = draftId
        case .newWithText(_, let keepPrivate):
            item = Item(title: trimmed)
            item.id = draftId
            item.keepPrivate = keepPrivate ? true : nil
        case .edit(let existing): item = existing
        }

        item.title = savedTitle
        item.kind = kind
        item.importance = importance
        item.firmness = kind == .plan ? firmness : .flexible
        item.area = area == .personal ? nil : area
        item.dueAt = kind == .task && hasDue ? dueAt : nil
        when.apply(to: &item, now: Date(), calendar: .current)

        let trimmedWaiting = waitingOn.trimmingCharacters(in: .whitespacesAndNewlines)
        item.waitingOn = kind == .loop && !trimmedWaiting.isEmpty ? trimmedWaiting : nil
        let trimmedNote = note.trimmingCharacters(in: .whitespacesAndNewlines)
        item.note = trimmedNote.isEmpty ? nil : trimmedNote
        let trimmedLocation = location.trimmingCharacters(in: .whitespacesAndNewlines)
        item.location = trimmedLocation.isEmpty ? nil : trimmedLocation
        item.place = trimmedLocation.isEmpty ? nil : place
        if remindHere, let spot = item.place, canTagHere(spot) {
            MyPlaces.tag(MyPlace(name: trimmedLocation, place: spot), in: &myPlaces)
        }
        item.people = CaptureMapper.cleanPeople(people)
        // Only what differs from my style is kept, so changing my style later still applies.
        let styleChoice = Reminders.defaults(for: item, planning: SetupAnswers.current().planning)
        item.reminders = reminderChoice.flatMap { $0 == styleChoice ? nil : $0 }
        item.keepReminding = item.timePrecision == .exact ? keepReminding : nil

        item.repeatRule = repeatRule(start: item.startAt)
        if item.repeatRule != nil && item.startAt == nil {
            // Repeating needs a first day: today.
            item.timePrecision = .day
            item.startAt = Calendar.current.startOfDay(for: Date())
        }

        if item.status == .open && kind == .loop { item.status = .waiting }
        if item.status == .waiting && kind != .loop { item.status = .open }

        // Lands on work or school hours: ask once (by the hour and in between planners).
        let timeChanged: Bool = {
            guard case .edit(let existing) = target else { return true }
            return existing.startAt != item.startAt || existing.endAt != item.endAt
        }()
        if timeChanged, SetupAnswers.current().planning != .messy,
           let block = RealityCheck.duringSchedule(item, schedules: store.schedules, calendar: .current) {
            workAsk = WorkAsk(item: item, block: block)
            return
        }
        proceed(item)
    }

    private func minutesOf(_ date: Date) -> Int {
        let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
        return (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
    }

    /// After the work-hours question: the "moved again" one, then saving.
    private func proceed(_ item: Item) {
        // A new day or time for something I've moved a few times already: ask first.
        if case .edit(let existing) = target,
           existing.startAt != item.startAt || existing.timePrecision != item.timePrecision
               || existing.partOfDay != item.partOfDay,
           let times = store.movesToAskAbout(existing) {
            let saved = item
            moveAsk = MoveAgainAsk(item: existing, times: times) { commit(saved) }
            return
        }
        commit(item)
    }

    private func commit(_ item: Item) {
        if isNew {
            store.add(item)
        } else {
            store.update(item)
        }
        // Pick from a list: the spot it came from shows it's planned. Another place unlinks it.
        if let picked = pickedEntry, item.location == Self.placeText(picked) {
            store.setPickedEntry(picked, for: item.id)
        } else if case .edit(let existing) = target, existing.location != item.location {
            store.setPickedEntry(nil, for: item.id)
        }
        store.apply(linkDraft, to: .item(item.id))
        linkDraft = LinkDraft()
        Haptics.light()
        if !invitees.isEmpty {
            let ids = invitees.map(\.id)
            Task {
                do {
                    try await Friends.shared.share(item, with: ids)
                    invitees = []
                    finish()
                } catch {
                    inviteProblem = "Saved, but the invite didn't go out: \(error.localizedDescription)"
                }
            }
            return
        }
        finish()
    }

    /// What the place reads once picked from a list: the map place, else its name and where.
    static func placeText(_ entry: ListEntry) -> String {
        if let place = entry.place { return place.label }
        let location = entry.location?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let name = entry.text.trimmingCharacters(in: .whitespacesAndNewlines)
        return location.isEmpty ? name : "\(name), \(location)"
    }

    /// Who's already on this plan, besides me.
    private var sharedMembers: [Share.Member] {
        guard case .edit(let item) = target else { return [] }
        return store.share(for: item.id)?.others ?? []
    }

    /// Friends can be invited to a dated plan or to-do that doesn't repeat.
    private var canInvite: Bool {
        guard Friends.shared.isAvailable, when.kind != .none, repeatOption == .never else { return false }
        if kind == .task && hasDue { return false }
        if case .edit(let item) = target { return item.status == .open && item.sessionFor == nil }
        return true
    }

    private func finish() {
        // Saved changes show in the details; a new one is done.
        if isNew { NewDraft.clear() }
        if isNew { dismiss() } else { showsDetails = true }
    }

    /// A small "Plan ▾" chip that opens a menu. Picking marks it as mine, so guesses
    /// from the title leave it alone.
    private func menuChip<Value: Hashable>(
        _ options: [Value], _ selection: Binding<Value>, _ label: @escaping (Value) -> String, _ field: Field,
        detail: ((Value) -> String)? = nil
    ) -> some View {
        let picked = Binding<Value>(
            get: { selection.wrappedValue },
            set: {
                selection.wrappedValue = $0
                touched.insert(field)
                Haptics.tap()
            })
        return Menu {
            if let detail {
                // Each choice says what it means, right where it's picked.
                ForEach(options, id: \.self) { option in
                    Button {
                        picked.wrappedValue = option
                    } label: {
                        if option == selection.wrappedValue {
                            Label(label(option), systemImage: "checkmark")
                        } else {
                            Text(label(option))
                        }
                        Text(detail(option))
                    }
                }
            } else {
                Picker(selection: picked) {
                    ForEach(options, id: \.self) { option in
                        Text(label(option)).tag(option)
                    }
                } label: {
                    EmptyView()
                }
            }
        } label: {
            HStack(spacing: 4) {
                Text(label(selection.wrappedValue))
                Image(systemName: "chevron.down")
                    .font(.caption2.weight(.semibold))
            }
            .font(.subheadline.weight(.medium))
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(Theme.surfaceSecondary, in: Capsule())
            .foregroundStyle(Theme.text)
            .overlay { Capsule().strokeBorder(Theme.outline) }
        }
    }

    // MARK: - Repeat

    /// The day it's on as the form stands, for "Every month on the 9th".
    // MARK: - Reminders

    /// The item as the form has it now, for working out reminders.
    private var draftItem: Item {
        var draft = Item(title: title)
        if case .edit(let existing) = target { draft = existing }
        draft.kind = kind
        draft.importance = importance
        draft.firmness = kind == .plan ? firmness : .flexible
        when.apply(to: &draft, now: Date(), calendar: .current)
        return draft
    }

    private var planning: SetupAnswers.Planning { SetupAnswers.current().planning }

    /// The night before, heads-ups (for an exact time), and "keep reminding me".
    private var remindersSection: some View {
        let draft = draftItem
        let shown = reminderChoice ?? Reminders.defaults(for: draft, planning: planning)
        let timed = draft.timePrecision == .exact && draft.startAt != nil
        return Group {
            Section {
                reminderRow("The night before", "In your evening check-in", on: shown.nightBefore) {
                    var choice = shown
                    choice.nightBefore.toggle()
                    reminderChoice = choice
                }
                if timed, let start = draft.startAt {
                    ForEach(Reminders.options, id: \.self) { minutes in
                        let at = start.addingTimeInterval(-TimeInterval(minutes * 60))
                        reminderRow(Reminders.label(minutes), at.formatted(date: .omitted, time: .shortened),
                                    on: shown.minutesBefore.contains(minutes)) {
                            var choice = shown
                            if let index = choice.minutesBefore.firstIndex(of: minutes) {
                                choice.minutesBefore.remove(at: index)
                            } else {
                                choice.minutesBefore.append(minutes)
                            }
                            reminderChoice = choice
                        }
                    }
                }
            } header: {
                Label("Reminders", systemImage: "bell")
            } footer: {
                if reminderChoice == nil || reminderChoice == Reminders.defaults(for: draft, planning: planning) {
                    Text("Ticked ones come from how you plan (\(planning.shortLabel)). Change them for just this one.")
                } else {
                    Button("Back to how I plan (\(planning.shortLabel))") { reminderChoice = nil }
                        .font(.footnote.weight(.semibold))
                }
            }

            if timed {
                Section {
                    Toggle(isOn: Binding(
                        get: { keepReminding != nil },
                        set: { keepReminding = $0 ? (keepReminding ?? 30) : nil }
                    )) {
                        Label {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Keep reminding me").font(.body.weight(.semibold))
                                Text("Until you answer. Quiet overnight.")
                                    .font(.footnote)
                                    .foregroundStyle(Theme.secondaryText)
                            }
                        } icon: {
                            Image(systemName: "repeat")
                        }
                    }
                    if let every = keepReminding {
                        ChipPicker(options: Reminders.keepOptions, selection: Binding(
                            get: { every }, set: { keepReminding = $0 }
                        ), label: { $0 == 60 ? "1 hour" : "\($0) min" })
                        Text(Reminders.keepSummary(for: draft, every: every, choice: shown))
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(Theme.primary)
                    }
                }
            }
        }
    }

    private func reminderRow(_ title: String, _ detail: String, on: Bool, toggle: @escaping () -> Void) -> some View {
        Button {
            Haptics.tap()
            toggle()
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).foregroundStyle(Theme.text)
                    Text(detail).font(.footnote).foregroundStyle(Theme.secondaryText)
                }
                Spacer()
                if on {
                    Image(systemName: "checkmark")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(Theme.primary)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private var draftStart: Date? {
        var draft = Item(title: "")
        when.apply(to: &draft, now: Date(), calendar: .current)
        return draft.startAt ?? Calendar.current.startOfDay(for: Date())
    }

    private var repeatOptions: [RepeatOption] {
        RepeatOption.presets + [.custom]
    }

    private func repeatLabel(_ option: RepeatOption) -> String {
        if option == .custom, repeatOption == .custom, var rule = openRepeatRule(start: draftStart) {
            rule.until = nil  // the last day has its own row
            return Repeats.describe(rule, start: draftStart, calendar: .current)
        }
        return option.label
    }

    private func repeatRule(start: Date?) -> RepeatRule? {
        guard var rule = openRepeatRule(start: start) else { return nil }
        let first = start ?? Calendar.current.startOfDay(for: Date())
        rule.until = RepeatEnd.until(repeatEnd, rule: rule, start: first, date: repeatEndDate,
                                     times: repeatTimes, calendar: .current)
        rule.skips = editedItem?.repeatRule?.skips  // dates I skipped stay off
        return rule
    }

    /// The repeat as picked, with no last day yet.
    private func openRepeatRule(start: Date?, option: RepeatOption? = nil) -> RepeatRule? {
        let days = repeatDays.isEmpty ? nil : repeatDays.sorted()
        switch option ?? repeatOption {
        case .never: return nil
        case .daily: return RepeatRule(unit: .day)
        case .weekdays: return RepeatRule(unit: .week, weekdays: [2, 3, 4, 5, 6])
        case .weekly: return RepeatRule(unit: .week, weekdays: days)
        case .everyTwoWeeks: return RepeatRule(every: 2, unit: .week, weekdays: days)
        case .monthly: return RepeatRule(unit: .month, monthDay: start.map { Calendar.current.component(.day, from: $0) })
        case .yearly: return RepeatRule(unit: .year)
        case .custom:
            let monthDay = editedItem?.repeatRule.flatMap { $0.unit == .month ? $0.monthDay : nil }
            return RepeatOption.customRule(every: customEvery, unit: customUnit, weekdays: repeatDays,
                                           monthDay: monthDay, start: start)
        }
    }

    /// A new due date starts at 11:59 PM a week from today (most portals close at midnight).
    private static func defaultDue() -> Date {
        let calendar = Calendar.current
        let day = calendar.date(byAdding: .day, value: 7, to: calendar.startOfDay(for: Date())) ?? Date()
        return calendar.date(bySettingHour: 23, minute: 59, second: 0, of: day) ?? day
    }

    // MARK: - Labels

    private static func kindLabel(_ kind: Item.Kind) -> String {
        switch kind {
        case .task: return "To-do"
        case .plan: return "Plan"
        case .loop: return "Waiting on"
        case .money: return "Money"
        case .recurring: return "Recurring"
        }
    }

    private static func importanceLabel(_ importance: Item.Importance) -> String {
        importance == .must ? "Has to happen" : "Nice to have"
    }

    private static func firmnessLabel(_ firmness: Item.Firmness) -> String {
        switch firmness {
        case .tentative: return "🤔 Maybe"
        case .flexible: return "Flexible"
        case .locked: return "🔒 Locked"
        }
    }

    private static func importanceDetail(_ importance: Item.Importance) -> String {
        importance == .must ? "Keeps coming back till it's done" : "Quietly lets go if you miss it"
    }

    private static func firmnessDetail(_ firmness: Item.Firmness) -> String {
        switch firmness {
        case .tentative: return "Might not happen"
        case .flexible: return "Happening, but the time can move"
        case .locked: return "Booked: the time never moves"
        }
    }
}
