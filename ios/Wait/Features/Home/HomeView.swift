import SwiftUI

/// "Your day": today's schedule and to-dos, upcoming plans, and what I'm waiting on.
struct HomeView: View {
    let now: Date

    @Environment(ItemStore.self) private var store
    @State private var editorTarget: ItemEditorView.Target?
    @State private var showsDone = false
    /// "You may have missed 2 things" opened.
    @State private var showsMissed = false
    /// Let go from the card (kept on the phone).
    @State private var letGo = Missed.letGoIds()
    /// The Someday pile: things with no time on purpose.
    @State private var showsSomeday = false
    /// What "Find times" just did, shown with Undo until I close it.
    @State private var picked: CaptureResult?
    /// Something wait. noticed (Patterns), one at a time.
    @State private var insight: Patterns.Insight?
    /// Today folded to its first few (not for by-the-hour planners).
    @State private var showsAllToday = false
    /// Which of wait.'s suggestions shows (one at a time).
    @State private var suggestionIndex = 0
    /// My places, for "Tag HEB?" (saved by the editor below).
    @State private var myPlaces = MyPlaces.load()
    @State private var editingPlace: MyPlaceEditor.Target?
    /// Offers answered this session, so the card goes away at once.
    @State private var answeredOffers: Set<String> = []
    /// Messy planners: "This week: …" opened.
    @State private var showsComingUp = false
    /// The evening I last talked through (or waved off): see Debrief.
    @AppStorage(Debrief.storageKey) private var debriefDay = ""
    /// "" = everything; "school" / "work" / "personal" = just that. See AreaFilter.
    @AppStorage(AreaFilter.storageKey) private var areaFilter = ""
    /// School & work tags on (Profile). Off: no chips, nothing filtered.
    @AppStorage(Areas.enabledKey) private var areasOn = false
    @State private var showsSettings = false
    @State private var showsYou = false
    @State private var friends = Friends.shared
    @State private var inbox = InboxState.shared
    /// Bumped when Later is tapped on Do this now, so the next one shows.
    @State private var skipRev = 0
    @State private var showsInbox = false
    /// "Add your work hours?" shown once (for people who had areas on before schedules).
    @State private var tipLog = TipLog.load()
    @State private var showsStyle = false
    @AppStorage("hoursCardSeen") private var hoursCardSeen = false
    @State private var addsHours: Schedule?
    /// A calendar event from the phone (Up next): its read-only sheet.
    @State private var phoneEvent: Item?

    /// Watched so the chips follow what's on my plate.
    @AppStorage(SetupAnswers.answersKey) private var setupData: Data?
    /// Only what's on my plate: Personal, plus School and/or Work.
    private var plateAreas: [Item.Area] { AreaFilter.areas(for: SetupAnswers.current().plate) }
    /// The area Home shows ("" = all). All while areas are off, or once that area leaves my plate.
    private var shownArea: String {
        guard areasOn, let area = Item.Area(rawValue: areaFilter), plateAreas.contains(area) else { return "" }
        return areaFilter
    }

    var body: some View {
        // My items plus events from the phone's calendar (read only, never saved).
        let agenda = Agenda.build(from: AreaFilter.apply(store.items + store.phoneEvents, shownArea), now: now)
        let plans = agenda.upcomingAll
        let someday = agenda.anytime.filter { !Slotting.needsTime($0) }.count
        let needingTimes = store.needingTimes.count
        let planning = SetupAnswers.current().planning
        let waiting = inbox.entries(store: store, friends: friends, now: now)

        NavigationStack {
            List {
                header(agenda, unread: Inbox.unread(waiting, read: inbox.read))

                // Friend requests, invites, asks and what I put off: one line that folds open.
                InboxFold(entries: waiting, onOpenInbox: { showsInbox = true })

                // At night, talking the day through comes first.
                if Debrief.offers(now: now, handled: debriefDay) {
                    debriefSection
                }

                topCard(next: Today.next(store.items + store.phoneEvents, now: now), planning: planning)

                // My calendar: access off, a lost work calendar, or a plan whose event changed.
                CalendarChangeCard()

                // A calendar that sounds like work or school: asked once.
                CalendarAskCard()

                // Light day: a few ideas for the free time. Busy day: only "Too much?" in Today.
                if shownArea.isEmpty || shownArea == Item.Area.personal.rawValue {
                    IdeasCard(now: now)
                }

                if let tip = todaysTip {
                    Section {
                        TipCard(tip: tip, onYes: { answer(tip, yes: true) }, onNo: { answer(tip, yes: false) })
                            .onAppear { noteShown(tip) }
                    }
                    .listRowBackground(Theme.surface)
                }

                todaySection(agenda, planning: planning)

                missedSection(Missed.items(AreaFilter.apply(store.items, shownArea), now: now,
                                           calendar: .current, letGo: letGo))

                if !store.habits.isEmpty && (shownArea.isEmpty || shownArea == Item.Area.personal.rawValue) {
                    HabitsSection(now: now)
                }

                suggestionCard(suggestions(needingTimes: needingTimes))

                comingUpSection(HomeFocus.comingUp(due: agenda.due, plans: plans), planning: planning)

                if !agenda.waiting.isEmpty {
                    Section {
                        ForEach(agenda.waiting) { item in
                            WaitingRowView(item: item, now: now)
                                .itemRowActions(item, store: store) { editorTarget = .edit(item) }
                        }
                    } header: {
                        SectionTitle("Waiting for an update")
                    }
                }

                if someday > 0 {
                    Section {
                        Button { showsSomeday = true } label: {
                            HStack {
                                Label("Someday · \(someday)", systemImage: "sparkles")
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.footnote.weight(.semibold))
                                    .foregroundStyle(Theme.secondaryText)
                            }
                        }
                        .foregroundStyle(Theme.text)
                        .listRowBackground(Theme.surface)
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .foregroundStyle(Theme.text)
            .toolbar(.hidden, for: .navigationBar)
            .refreshable { await LiveRefresh.now() }
        }
        .task(id: store.items) {
            refreshInsight()
            catchUpTips()
        }
        .onAppear { catchUpTips() }
        .onChange(of: now) { refreshInsight() }
        .sheet(item: $editorTarget) { target in
            ItemEditorView(target: target)
                .environment(store)
        }
        .sheet(item: $phoneEvent) { event in
            CalendarEventSheet(item: event)
                .environment(store)
        }
        .sheet(isPresented: $showsSomeday) {
            TodosView(now: now)
                .environment(store)
                .presentationDragIndicator(.visible)
        }
        .sheet(item: $addsHours) { schedule in
            ScheduleEditorView(schedule: schedule)
        }
        .myPlacesEditor($editingPlace, places: $myPlaces)
        .onChange(of: showsSettings) { _, shows in
            if !shows { myPlaces = MyPlaces.load() }  // tagged or removed one in Settings
        }
        .sheet(isPresented: $showsSettings) {
            SettingsView()
                .environment(store)
                .environment(SyncService.shared)
        }
        .sheet(isPresented: $showsInbox) {
            InboxSheet(now: now)
                .environment(store)
        }
        .sheet(isPresented: $showsYou) {
            YouView()
                .environment(store)
        }
        .sheet(isPresented: $showsStyle) {
            NavigationStack {
                NotificationStyleView()
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Done") { showsStyle = false }
                        }
                    }
            }
        }
    }

    // MARK: - Tips

    private var todaysTip: HomeTip? {
        let context = TipContext(
            items: store.items,
            friendsAvailable: friends.isAvailable,
            mustIsBig: NotificationSettings.current().level(for: .must) == .big,
            wakeItemIds: Set(WakeUpCenter.shared.wakes.map(\.itemId)))
        return Tips.pick(context, log: tipLog, now: now, calendar: .current)
    }

    /// Ticks off what I've clearly used already, and remembers my first day (no tips on it).
    private func catchUpTips() {
        var log = TipLog.load()
        if log.firstSeen == nil { log.firstSeen = Date() }
        log.used.formUnion(Tips.alreadyUsed(
            items: store.items, friends: friends.friends.count, places: myPlaces.count,
            wakes: WakeUpCenter.shared.wakes.count,
            pickedStyle: UserDefaults.standard.data(forKey: NotificationSettings.key) != nil))
        log.save()
        tipLog = log
    }

    private func noteShown(_ tip: HomeTip) {
        let today = Tips.dayKey(now, calendar: .current)
        var log = TipLog.load()  // the chat may have ticked something off since
        guard log.shownDay != today else { return }
        log.shownDay = today
        log.shownTip = tip.feature
        log.save()
        tipLog = log
    }

    private func answer(_ tip: HomeTip, yes: Bool) {
        Haptics.tap()
        var log = TipLog.load()
        log.answered.insert(tip.feature)
        log.save()
        withAnimation { tipLog = log }
        guard yes else { return }
        switch tip.action {
        case .chat(let chat): TipOpener.chat(chat)
        case .photos: TipOpener.photos()
        case .friends: showsYou = true
        case .notificationStyle: showsStyle = true
        case .myPlaces: showsSettings = true
        case .wakeUp(let itemId): TipOpener.wakeUp(itemId: itemId, store: store)
        case .none: break
        }
    }

    // MARK: - Evening debrief

    /// From 6 PM: "How'd today go?" with a button to talk it through.
    private var debriefSection: some View {
        Section {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Image(systemName: "moon.stars")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.primary)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("How'd today go?")
                            .font(.body.weight(.semibold))
                        Text("Talk it through. wait. checks things off and learns what you like. Not now? Just tell wait. later.")
                            .font(.subheadline)
                            .foregroundStyle(Theme.secondaryText)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                HStack(spacing: 10) {
                    Button {
                        AppRouter.shared.showsDebrief = true
                    } label: {
                        Label("Talk about it", systemImage: "mic.fill")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .background(Theme.primary, in: Capsule())
                            .foregroundStyle(Theme.onPrimary)
                    }
                    Button {
                        withAnimation { Debrief.markHandled() }
                    } label: {
                        Text("Not tonight")
                            .font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 10)
                            .foregroundStyle(Theme.primary)
                    }
                }
                .buttonStyle(.plain)
            }
            .padding(.vertical, 6)
            .listRowBackground(Theme.surface)
        }
    }

    // MARK: - Patterns

    private func refreshInsight() {
        withAnimation { insight = store.insights(now: Date()).first }
    }

    /// One-time nudge: optional, gone after either button.
    private var hoursSection: some View {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Image(systemName: "briefcase")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.onComplementary)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Add your work or school hours?")
                            .font(.body.weight(.semibold))
                        Text("Optional. wait. will plan around them and know what \"after work\" means. You can also just tell wait. or send a screenshot.")
                            .font(.subheadline)
                            .foregroundStyle(Theme.secondaryText)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                HStack(spacing: 20) {
                    Button {
                        hoursCardSeen = true
                        addsHours = Schedule(name: "Work")
                    } label: {
                        Text("Set up now")
                            .font(.subheadline.weight(.semibold))
                            .padding(.vertical, 6)
                            .foregroundStyle(Theme.onComplementary)
                    }
                    Button {
                        hoursCardSeen = true
                    } label: {
                        Text("Later")
                            .font(.subheadline.weight(.semibold))
                            .padding(.vertical, 6)
                            .foregroundStyle(Theme.secondaryText)
                    }
                }
                .buttonStyle(.plain)
            }
    }

    private func insightSection(_ insight: Patterns.Insight) -> some View {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Image(systemName: insight.systemImage)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.onComplementary)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(insight.title)
                            .font(.body.weight(.semibold))
                        Text(insight.message)
                            .font(.subheadline)
                            .foregroundStyle(Theme.secondaryText)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                HStack(spacing: 20) {
                    if case .keepsMoving(let item, _) = insight.kind {
                        Button {
                            store.dismiss(insight)
                            editorTarget = .edit(item)
                        } label: {
                            Text("Pick a time")
                                .font(.subheadline.weight(.semibold))
                                .padding(.vertical, 6)
                                .foregroundStyle(Theme.onComplementary)
                        }
                        Button {
                            store.dismiss(insight)
                            store.drop(item)
                            Haptics.light()
                        } label: {
                            Text("Let it go")
                                .font(.subheadline.weight(.semibold))
                                .padding(.vertical, 6)
                                .foregroundStyle(Theme.secondaryText)
                        }
                    }
                    if case .learned(_, let upcoming, _) = insight.kind {
                        if upcoming != nil {
                            Button {
                                store.makeRepeat(insight)
                                Haptics.success()
                                refreshInsight()
                            } label: {
                                Text("Make it repeat")
                                    .font(.subheadline.weight(.semibold))
                                    .padding(.vertical, 6)
                                    .foregroundStyle(Theme.onComplementary)
                            }
                        }
                        Button {
                            store.remember(insight)
                            Haptics.success()
                            refreshInsight()
                        } label: {
                            Text(insight.id.hasPrefix("hardclass-") ? "Give it more time" : "Remember it")
                                .font(.subheadline.weight(.semibold))
                                .padding(.vertical, 6)
                                .foregroundStyle(upcoming == nil ? Theme.onComplementary : Theme.secondaryText)
                        }
                    }
                    Button {
                        store.dismiss(insight)
                        refreshInsight()
                    } label: {
                        Text(insight.isNews ? "Nice" : "Not now")
                            .font(.subheadline.weight(.semibold))
                            .padding(.vertical, 6)
                            .foregroundStyle(Theme.secondaryText)
                    }
                }
                .buttonStyle(.plain)
            }
    }

    // MARK: - Lists meet plans

    /// "🛒 While you're there: conditioner, eggs" and "🧳 Pack: 5 things on Packing".
    private func links(for item: Item) -> [String] {
        PlanLinks.lines(for: item, lists: store.lists, entries: store.entries)
    }

    private func visitSection(_ visit: PlanLinks.Visit) -> some View {
            VStack(alignment: .leading, spacing: 10) {
                Text("How was \(visit.entry.text)?")
                    .font(.body.weight(.semibold))
                Text("It was on \(visit.list.name).")
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondaryText)
                HStack(spacing: 20) {
                    Button {
                        store.finishVisit(visit, loved: true)
                        Haptics.success()
                    } label: {
                        Label("Loved it", systemImage: "heart.fill")
                            .font(.subheadline.weight(.semibold))
                            .padding(.vertical, 6)
                            .foregroundStyle(Theme.onComplementary)
                    }
                    Button {
                        store.finishVisit(visit, loved: false)
                        Haptics.light()
                    } label: {
                        Text("It was fine")
                            .font(.subheadline.weight(.semibold))
                            .padding(.vertical, 6)
                            .foregroundStyle(Theme.secondaryText)
                    }
                }
                .buttonStyle(.plain)
            }
    }

    // MARK: - Picking times

    private func findTimesSection(count: Int) -> some View {
            VStack(alignment: .leading, spacing: 10) {
                Text(count == 1 ? "1 to-do doesn't have a time yet" : "\(count) to-dos don't have a time yet")
                    .font(.body.weight(.semibold))
                Text("I'll put them in your free time so they don't get forgotten. You can move any of them.")
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
                Button {
                    let result = store.pickTimes(now: Date())
                    Haptics.success()
                    withAnimation { picked = result }
                } label: {
                    Label("Find times", systemImage: "clock.badge.checkmark")
                        .font(.subheadline.weight(.semibold))
                        .padding(.vertical, 6)
                        .foregroundStyle(Theme.onComplementary)
                }
                .buttonStyle(.plain)
            }
    }

    private func pickedSection(_ result: CaptureResult) -> some View {
            VStack(alignment: .leading, spacing: 8) {
                Text(result.changes.isEmpty
                     ? "Couldn't find free time this week. Try moving something."
                     : "Put \(result.changes.count) on your schedule ✨")
                    .font(.body.weight(.semibold))
                ForEach(result.changes) { change in
                    HStack {
                        Text(change.after.title)
                            .lineLimit(1)
                        Spacer()
                        Text(change.after.startAt.map { ItemFormat.shortDay($0, now: now) + ", "
                            + $0.formatted(date: .omitted, time: .shortened) } ?? "")
                            .foregroundStyle(Theme.secondaryText)
                            .monospacedDigit()
                    }
                    .font(.subheadline)
                }
                HStack {
                    if !result.changes.isEmpty {
                        Button {
                            store.undoCapture(result)
                            withAnimation { picked = nil }
                        } label: {
                            Label("Undo", systemImage: "arrow.uturn.backward")
                        }
                    }
                    Spacer()
                    Button("Done") { withAnimation { picked = nil } }
                        .fontWeight(.semibold)
                }
                .font(.subheadline)
                .buttonStyle(.borderless)
                .padding(.top, 2)
            }
    }

    // MARK: - Top

    private func header(_ agenda: Agenda, unread: Int) -> some View {
        Section {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("wait.")
                        .font(Theme.wordmark(size: 22))
                        .foregroundStyle(Theme.primary)
                    Spacer()
                    Button {
                        showsInbox = true
                    } label: {
                        Image(systemName: "bell")
                            .font(.body)
                            .foregroundStyle(Theme.text)
                            .frame(width: 44, height: 44)
                            .background(Theme.surfaceSecondary, in: Circle())
                            .overlay(Circle().strokeBorder(Theme.outline))
                            .overlay(alignment: .topTrailing) {
                                if unread > 0 {
                                    Text("\(unread)")
                                        .font(.caption2.weight(.bold))
                                        .foregroundStyle(.white)
                                        .frame(minWidth: 18, minHeight: 18)
                                        .background(Color.red, in: Capsule())
                                        .overlay(Capsule().strokeBorder(Theme.background, lineWidth: 2))
                                        .offset(x: -1, y: -1)
                                }
                            }
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel(unread == 0 ? "Inbox" : "Inbox, \(unread) new")
                    Button {
                        showsYou = true
                    } label: {
                        Image(systemName: "person.fill")
                            .font(.body)
                            .foregroundStyle(Theme.text)
                            .frame(width: 44, height: 44)
                            .background(Theme.surfaceSecondary, in: Circle())
                            .overlay(Circle().strokeBorder(Theme.outline))
                    }
                    .buttonStyle(.borderless)
                    .tourTarget(.you)
                    .accessibilityLabel("You, friends and Settings")
                }
                // Today, at a glance: a big date tile, then the greeting. The date is said once.
                HStack(alignment: .center, spacing: 14) {
                    TodayTile(date: now)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(Today.greeting(at: now, calendar: .current))
                            .font(.largeTitle.weight(.bold))
                            .foregroundStyle(Theme.text)
                            .minimumScaleFactor(0.6)
                            .lineLimit(1)
                        Text(headerLine(agenda))
                            .font(.subheadline)
                            .foregroundStyle(Theme.secondaryText)
                            .lineLimit(2)
                    }
                    Spacer(minLength: 0)
                }
                .accessibilityElement(children: .combine)
                if areasOn && (AreaFilter.offered(store.items) || !areaFilter.isEmpty) {
                    ChipPicker(
                        options: [""] + plateAreas.map(\.rawValue),
                        selection: Binding(get: { shownArea }, set: { areaFilter = $0 }),
                        label: { Item.Area(rawValue: $0)?.title ?? "All" })
                }
            }
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: 8, leading: 4, bottom: 4, trailing: 0))
        }
    }

    /// "1 plan and 1 thing to do · 0 of 2 done".
    private func headerLine(_ agenda: Agenda) -> String {
        var line = Today.summary(agenda)
        if let progress = Today.progress(agenda), progress.done > 0 || progress.total > 1 {
            line += " · \(progress.done) of \(progress.total) done"
        }
        return line
    }

    // MARK: - The one loud card

    /// Messy planners: "Do this now" when something important fits; otherwise Up next.
    @ViewBuilder
    private func topCard(next: Item?, planning: SetupAnswers.Planning) -> some View {
        if planning == .messy,
           let pick = HomeFocus.doThisNow(
            AreaFilter.apply(store.items, shownArea), skipping: skippedToday,
            now: now, hours: store.dayHours(now: now), calendar: .current) {
            doThisNow(pick, before: next)
        } else if let next {
            upNext(next, then: planning == .byTheHour ? nil
                   : HomeFocus.thenDue(store.items, after: next, now: now, calendar: .current))
        }
    }

    /// "Up next · in 25 min": the next timed thing, and what's due right after.
    private func upNext(_ item: Item, then: Item?) -> some View {
        Section {
            VStack(alignment: .leading, spacing: 10) {
                Button {
                    if CalendarMirror.isEvent(item) { phoneEvent = item } else { editorTarget = .edit(item) }
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("UP NEXT · " + Today.countdown(to: item.startAt ?? now, now: now).uppercased())
                            .font(.caption.weight(.bold))
                            .tracking(0.6)
                        Text(item.title)
                            .font(.title2.weight(.bold))
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                        Text(upNextDetail(item))
                            .font(.subheadline.weight(.medium))
                            .lineLimit(2)
                        LinkLines(lines: links(for: item))
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                if let then, let due = then.dueAt {
                    Divider().overlay(Theme.onPrimary.opacity(0.3))
                    Button { editorTarget = .edit(then) } label: {
                        (Text("Then: ") + Text(then.title).bold()
                         + Text(" · due \(due.formatted(date: .omitted, time: .shortened)), \(Today.countdown(to: due, now: now))"))
                            .font(.subheadline)
                            .multilineTextAlignment(.leading)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .buttonStyle(.plain)
                }
            }
            .foregroundStyle(Theme.onPrimary)
            .padding(.vertical, 8)
            .tourTarget(.topCard)
            .listRowBackground(Theme.primary)
        }
    }

    /// "22:30 – 23:15 · 📍 Dr. Patel"
    private func upNextDetail(_ item: Item) -> String {
        var parts: [String] = []
        if let start = item.startAt {
            var time = start.formatted(date: .omitted, time: .shortened)
            if let end = item.endAt { time += " – " + end.formatted(date: .omitted, time: .shortened) }
            parts.append(time)
        }
        if let place = item.location { parts.append("📍 " + place) }
        return parts.joined(separator: " · ")
    }

    /// What I said Later to on Do this now, today.
    private var skippedToday: Set<String> {
        _ = skipRev
        return FocusSkips.ids(now: now)
    }

    /// Later on Do this now: the next one shows; this one comes back tomorrow.
    private func skipFocus(_ item: Item) {
        FocusSkips.skip(item.id, now: now)
        withAnimation { skipRev += 1 }
        Haptics.light()
    }

    /// "Do this now": one important thing, with Done or Later (shows the next one).
    private func doThisNow(_ pick: PickThree.Pick, before next: Item?) -> some View {
        Section {
            // One slim line, like the friend rows: what, how long, Done or Later.
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("DO THIS NOW · \(pick.minutes) MIN")
                        .font(.caption.weight(.bold))
                        .tracking(0.6)
                        .opacity(0.85)
                    Text(pick.item.title)
                        .font(.body.weight(.semibold))
                        .lineLimit(2)
                }
                .accessibilityElement(children: .combine)
                .accessibilityHint(doThisNowDetail(pick, before: next))
                Spacer(minLength: 4)
                Button {
                    store.complete(pick.item)
                    Haptics.success()
                } label: {
                    Text("Done")
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 14)
                        .frame(minHeight: 36)
                        .background(Theme.onPrimary, in: Capsule())
                        .foregroundStyle(Theme.primary)
                }
                Button {
                    skipFocus(pick.item)
                } label: {
                    Image(systemName: "clock")
                        .font(.subheadline.weight(.semibold))
                        .frame(width: 36, height: 36)
                        .background(Theme.onPrimary.opacity(0.18), in: Circle())
                }
                .accessibilityLabel("Later")
                .accessibilityHint("Shows the next one. This one comes back tomorrow.")
            }
            .buttonStyle(.borderless)
            .foregroundStyle(Theme.onPrimary)
            .padding(.vertical, 2)
            .tourTarget(.topCard)
            .listRowBackground(Theme.primary)
            // Either way: Later. Nothing goes to the inbox.
            .swipeActions(edge: .leading, allowsFullSwipe: true) {
                Button {
                    skipFocus(pick.item)
                } label: {
                    Label("Later", systemImage: "clock")
                }
                .tint(Theme.secondaryText)
            }
            .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                Button {
                    skipFocus(pick.item)
                } label: {
                    Label("Later", systemImage: "clock")
                }
                .tint(Theme.secondaryText)
            }
        }
    }

    /// "About 5 min · you have 16 min before Renew passport"
    private func doThisNowDetail(_ pick: PickThree.Pick, before next: Item?) -> String {
        var line = "About \(pick.minutes) min"
        if let next, let start = next.startAt, start > now {
            let left = Int(start.timeIntervalSince(now) / 60)
            line += left < 120 ? " · you have \(left) min before \(next.title)" : " · \(PickThree.why(pick.reason))"
        } else {
            line += " · " + PickThree.why(pick.reason)
        }
        return line
    }

    // MARK: - Today

    /// Not done, dropped or moved on: still waiting for me to say it happened.
    static func stillOpen(_ item: Item) -> Bool {
        item.status == .open || item.status == .waiting
    }

    /// Today's plans and to-dos. Folded to the first few unless I plan by the hour.
    private func todaySection(_ agenda: Agenda, planning: SetupAnswers.Planning) -> some View {
        let timeline = Today.timeline(agenda.todaySchedule, now: now, calendar: .current)
        let folds = planning != .byTheHour && !showsAllToday
        // Folded: what's still ahead, plus anything whose time passed but that I
        // haven't said happened (slept through the 7:00 pickup and went at 10).
        let ahead = timeline.filter { row in
            if case .item(let item, let past) = row { return !past || Self.stillOpen(item) }
            return false
        }
        let shownTimeline = folds ? Array(ahead.prefix(HomeFocus.todayRows)) : timeline
        let room = max(HomeFocus.todayRows - shownTimeline.count, 2)
        let shownTodos = folds ? Array(agenda.todayTodos.prefix(room)) : agenda.todayTodos
        let hidden = (folds ? ahead.count + agenda.todayTodos.count : 0) - shownTimeline.count - shownTodos.count
        // Busy = lots for today (or overdue), not everything I could do this week.
        let busy = Ideas.isBusy(AreaFilter.apply(store.items, shownArea), now: now, calendar: .current)

        return Section {
            if agenda.today.isEmpty {
                Text("Nothing on today ✨")
                    .foregroundStyle(Theme.secondaryText)
                    .listRowBackground(Theme.surface)
            }
            ForEach(shownTimeline) { row in
                switch row {
                case .now:
                    NowLine(now: now)
                case .item(let item, let past):
                    ScheduleRowView(
                        item: item, now: now, links: past ? [] : links(for: item), isPast: past,
                        onDone: past && Self.stillOpen(item) && !CalendarMirror.isEvent(item)
                            ? { ItemRowActions.toggleDone(item, store: store) } : nil)
                        .itemRowActions(item, store: store) { editorTarget = .edit(item) }
                }
            }
            ForEach(shownTodos) { item in
                ItemRowView(item: item, now: now, showsDay: false, links: links(for: item)) {
                    ItemRowActions.toggleDone(item, store: store)
                }
                .itemRowActions(item, store: store) { editorTarget = .edit(item) }
            }
            if hidden > 0 || (showsAllToday && planning != .byTheHour) {
                Button {
                    withAnimation { showsAllToday.toggle() }
                } label: {
                    Text(showsAllToday ? "Show less" : "Show all \(hidden + shownTimeline.count + shownTodos.count)")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.primary)
                }
                .buttonStyle(.borderless)
                .listRowBackground(Theme.surface)
            }
            if !agenda.doneToday.isEmpty {
                DisclosureGroup(isExpanded: $showsDone) {
                    ForEach(agenda.doneToday) { item in
                        ItemRowView(item: item, now: now, showsDay: false) {
                            ItemRowActions.toggleDone(item, store: store)
                        }
                        .itemRowActions(item, store: store) { editorTarget = .edit(item) }
                    }
                } label: {
                    Text(DoneLabel.text(today: agenda.doneToday.count, week: agenda.doneThisWeek))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.secondaryText)
                }
                .listRowBackground(Theme.surface)
            }
        } header: {
            SectionTitle("Today")
        } footer: {
            // Only when there's enough on my plate for choosing to be the hard part.
            if busy {
                Button {
                    AppRouter.shared.capture = CaptureRequest(start: .whatNow)
                } label: {
                    Text("Too much? What should I do now →")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.primary)
                }
                .buttonStyle(.borderless)
                .padding(.top, 4)
            }
        }
    }

    // MARK: - Missed

    /// Things from yesterday (musts from the last few days) I never said happened.
    /// One quiet, folded line; never in Today, never a notification.
    @ViewBuilder
    private func missedSection(_ missed: [Item]) -> some View {
        if !missed.isEmpty {
            Section {
                DisclosureGroup(isExpanded: $showsMissed) {
                    ForEach(missed) { item in
                        missedRow(item)
                            .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                Button("Let it go") { withAnimation { letItGo(item) } }
                                    .tint(Theme.secondaryText)
                            }
                    }
                    Button {
                        withAnimation { missed.forEach(letItGo) }
                    } label: {
                        Text(missed.count == 1 ? "Let it go" : "Let them all go")
                            .font(.subheadline)
                            .foregroundStyle(Theme.secondaryText)
                    }
                    .buttonStyle(.borderless)
                } label: {
                    Text(missed.count == 1 ? "You may have missed 1 thing" : "You may have missed \(missed.count) things")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.secondaryText)
                }
                .listRowBackground(Theme.surface)
            }
        }
    }

    private func missedRow(_ item: Item) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title)
                    .font(.body.weight(.semibold))
                    .lineLimit(2)
                Text(missedDay(item))
                    .font(.caption)
                    .foregroundStyle(Theme.secondaryText)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .onTapGesture { editorTarget = .edit(item) }
            Button {
                withAnimation { store.update(Self.movedToToday(item, now: now, calendar: .current)) }
                Haptics.light()
            } label: {
                Text("Today")
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 12)
                    .frame(height: 34)
                    .background(Theme.primarySoft, in: Capsule())
                    .foregroundStyle(Theme.primary)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Do \(item.title) today")
            Button {
                withAnimation { store.complete(item) }
                Haptics.success()
            } label: {
                Image(systemName: "checkmark")
                    .font(.subheadline.weight(.bold))
                    .frame(width: 34, height: 34)
                    .background(Theme.primary, in: Circle())
                    .foregroundStyle(Theme.onPrimary)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("\(item.title) happened")
        }
    }

    /// "Yesterday", "Mon"
    private func missedDay(_ item: Item) -> String {
        guard let day = item.startAt ?? item.dueAt else { return "" }
        if Calendar.current.isDateInYesterday(day) { return "Yesterday" }
        return day.formatted(.dateTime.weekday(.wide))
    }

    private func letItGo(_ item: Item) {
        Missed.letGo(item.id)
        letGo.insert(item.id)
    }

    /// "Do it today": on today, any time (its old time already passed).
    static func movedToToday(_ item: Item, now: Date, calendar: Calendar) -> Item {
        var moved = item
        let today = calendar.startOfDay(for: now)
        if item.daySpan(in: calendar) != nil || item.dueAt == nil {
            moved.timePrecision = .day
            moved.startAt = today
            moved.endAt = nil
            moved.partOfDay = nil
        }
        if item.dueAt != nil {
            moved.dueAt = calendar.date(bySettingHour: 23, minute: 59, second: 0, of: today)
        }
        return moved
    }

    // MARK: - wait.'s suggestions, one at a time

    private enum Suggestion: Identifiable {
        case picked(CaptureResult)
        case findTimes(Int)
        case insight(Patterns.Insight)
        case visit(PlanLinks.Visit)
        case hours
        case tagPlace(PlaceOffer)

        var id: String {
            switch self {
            case .picked: return "picked"
            case .findTimes: return "findTimes"
            case .insight(let insight): return "insight-" + insight.id
            case .visit(let visit): return "visit-" + visit.id
            case .hours: return "hours"
            case .tagPlace(let offer): return offer.id
            }
        }
    }

    private func suggestions(needingTimes: Int) -> [Suggestion] {
        var list: [Suggestion] = []
        if let picked {
            list.append(.picked(picked))
        } else if needingTimes > 0 {
            list.append(.findTimes(needingTimes))
        }
        if let insight { list.append(.insight(insight)) }
        if let visit = PlanLinks.visits(
            items: store.items, lists: store.lists, entries: store.entries, now: now, calendar: .current).first {
            list.append(.visit(visit))
        }
        if areasOn && !hoursCardSeen && store.schedules.isEmpty { list.append(.hours) }
        if let offer = PlaceOffer.next(
            habits: store.habits, lists: store.lists, items: store.items, places: myPlaces,
            now: now, calendar: .current,
            isAvailable: { !answeredOffers.contains($0) && Offers.available($0, now: now) }) {
            list.append(.tagPlace(offer))
        }
        return list
    }

    /// One soft card from wait., with "1 of 3 ›" to see the others.
    @ViewBuilder
    private func suggestionCard(_ list: [Suggestion]) -> some View {
        if !list.isEmpty {
            let index = suggestionIndex % list.count
            Section {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("FROM WAIT.")
                            .font(.caption.weight(.bold))
                            .tracking(0.6)
                        Spacer()
                        if list.count > 1 {
                            Button {
                                withAnimation { suggestionIndex = index + 1 }
                            } label: {
                                Text("\(index + 1) of \(list.count) ›")
                                    .font(.caption.weight(.semibold))
                                    .padding(.vertical, 4)
                            }
                            .buttonStyle(.borderless)
                            .accessibilityLabel("Next suggestion. \(index + 1) of \(list.count)")
                        }
                    }
                    .foregroundStyle(Theme.onComplementary)
                    suggestionBody(list[index])
                }
                .padding(.vertical, 4)
                .listRowBackground(Theme.complementarySoft)
            }
        }
    }

    @ViewBuilder
    private func suggestionBody(_ suggestion: Suggestion) -> some View {
        switch suggestion {
        case .picked(let result): pickedSection(result)
        case .findTimes(let count): findTimesSection(count: count)
        case .insight(let insight): insightSection(insight)
        case .visit(let visit): visitSection(visit)
        case .hours: hoursSection
        case .tagPlace(let offer): tagPlaceSection(offer)
        }
    }

    /// "Tag HEB so your list pops up when you're there?" Once; location is asked only after Yes.
    private func tagPlaceSection(_ offer: PlaceOffer) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Image(systemName: "mappin.and.ellipse")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.onComplementary)
                Text(offer.line)
                    .font(.body.weight(.semibold))
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 20) {
                Button {
                    answer(offer)
                    editingPlace = offer.suggestion.map { .new($0) } ?? .named(offer.name)
                } label: {
                    Text("Yes, tag it")
                        .font(.subheadline.weight(.semibold))
                        .padding(.vertical, 6)
                        .foregroundStyle(Theme.onComplementary)
                }
                Button { answer(offer) } label: {
                    Text("Not now")
                        .font(.subheadline)
                        .padding(.vertical, 6)
                        .foregroundStyle(Theme.secondaryText)
                }
            }
            .buttonStyle(.borderless)
        }
        .onAppear { Offers.noteShown(offer.id, now: now) }
    }

    private func answer(_ offer: PlaceOffer) {
        Offers.answer(offer.id)
        answeredOffers.insert(offer.id)
    }

    // MARK: - Coming up

    /// Due dates and plans after today, quieter than today. Messy planners: one line to open.
    @ViewBuilder
    private func comingUpSection(_ items: [Item], planning: SetupAnswers.Planning) -> some View {
        if !items.isEmpty {
            let shown = Array(items.prefix(HomeFocus.comingUpRows))
            if planning == .messy {
                Section {
                    DisclosureGroup(isExpanded: $showsComingUp) {
                        comingUpRows(shown, total: items.count)
                    } label: {
                        Text(comingUpSummary(items))
                            .font(.subheadline)
                            .foregroundStyle(Theme.secondaryText)
                    }
                    .listRowBackground(Theme.surface)
                }
            } else {
                Section {
                    comingUpRows(shown, total: items.count)
                } header: {
                    Text("Coming up")
                        .font(.headline)
                        .foregroundStyle(Theme.secondaryText)
                        .textCase(nil)
                }
            }
        }
    }

    @ViewBuilder
    private func comingUpRows(_ shown: [Item], total: Int) -> some View {
        ForEach(shown) { item in
            ComingUpRow(item: item, now: now)
                .itemRowActions(item, store: store) { editorTarget = .edit(item) }
        }
        if total > shown.count {
            Text("+\(total - shown.count) more in Calendar")
                .font(.footnote)
                .foregroundStyle(Theme.secondaryText)
                .listRowBackground(Theme.surface)
        }
    }

    /// "This week: 4 things due · 6 plans"
    private func comingUpSummary(_ items: [Item]) -> String {
        let due = items.filter { $0.dueAt != nil }.count
        let plans = items.count - due
        var parts: [String] = []
        if due > 0 { parts.append(due == 1 ? "1 thing due" : "\(due) things due") }
        if plans > 0 { parts.append(plans == 1 ? "1 plan" : "\(plans) plans") }
        return "Coming up: " + parts.joined(separator: " · ")
    }
}

/// One quiet line in Coming up: "Thu  07:00  Gym", "Sun  due 23:59  Bio: Ch. 12 quiz".
struct ComingUpRow: View {
    let item: Item
    let now: Date

    var body: some View {
        let date = HomeFocus.date(item)
        HStack(alignment: .center, spacing: 12) {
            if let date {
                DateTile(date: date, showsWeekday: true)
            } else {
                Color.clear.frame(width: 52, height: 1)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title)
                    .foregroundStyle(Theme.text)
                    .lineLimit(1)
                if let line = detail(date) {
                    Text(line)
                        .font(.footnote)
                }
            }
            Spacer(minLength: 0)
        }
        .font(.subheadline)
        .foregroundStyle(Theme.secondaryText)
        .listRowBackground(Theme.surface)
        .accessibilityElement(children: .combine)
    }

    private func detail(_ date: Date?) -> String? {
        if item.dueAt != nil, let date { return "Due " + date.formatted(date: .omitted, time: .shortened) }
        guard let date, item.timePrecision == .exact || item.timePrecision == .range else { return nil }
        var line = date.formatted(date: .omitted, time: .shortened)
        if let place = item.location { line += " · " + place }
        return line
    }
}
