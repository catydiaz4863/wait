import SwiftUI

/// "Your day": today's schedule and to-dos, upcoming plans, and what I'm waiting on.
struct HomeView: View {
    let now: Date

    @Environment(ItemStore.self) private var store
    @State private var editorTarget: ItemEditorView.Target?
    /// The + (37.1): the simple Add form.
    @State private var adding: AddStart?
    /// A request I sent a friend, tapped on Home (32.7).
    @State private var openAsk: FriendAsk?
    @State private var showsDone = false
    /// "You may have missed 2 things" opened.
    @State private var showsMissed = false
    /// Let go from the card (kept on the phone).
    @State private var letGo = Missed.letGoIds()
    /// The Someday pile: things with no time on purpose.
    @State private var showsSomeday = false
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
    /// "✨ What should I do?" is open.
    @State private var showsWhatNow = false
    /// Where ✨ shows: every day, only on free days, or off.
    @AppStorage(Ideas.showKey) private var showMode: Ideas.ShowMode = Ideas.showMode()
    @AppStorage(Ideas.hiddenKey) private var ideasHiddenDay = ""
    @State private var showsInbox = false
    /// "Add your work hours?" shown once (for people who had areas on before schedules).
    @State private var tipLog = TipLog.load()
    @State private var showsStyle = false
    @AppStorage("hoursCardSeen") private var hoursCardSeen = false
    /// New since the new setup: the starter card and the first-visit hint (FirstVisit.swift).
    @AppStorage(FreshStart.key) private var freshStart = false
    @AppStorage(FirstVisitHint.Place.home.key) private var homeHintSeen = false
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
        // To-dos with no date (and plans without one) aren't on Home: a row opens ✅ To-dos.
        let someday = agenda.anytime.count
        let planning = SetupAnswers.current().planning
        let waiting = inbox.entries(store: store, friends: friends, now: now)

        NavigationStack {
            List {
                header(agenda, unread: Inbox.unread(waiting, read: inbox.read))

                // iOS has notifications off: say so, quietly, until they're back on.
                NotificationsOffLine()
                // Tagged places, but iOS took "Always" away: say so, quietly.
                LocationOffLine()
                // wait.'s server isn't answering, or backing up hasn't worked for a day (X1, X3).
                BackupTroubleLine()

                // "You work today · 7 AM – 3 PM", an early one's wake-up, next week's shifts (38.3, 38.5).
                if shownArea != Item.Area.personal.rawValue {
                    WorkDaySection(now: now)
                }

                // Friend requests, invites, asks and what I put off: one line that folds open.
                InboxFold(entries: waiting, onOpenInbox: { showsInbox = true })

                // At night, talking the day through comes first (a Plus extra).
                if Debrief.offers(now: now, handled: debriefDay) && Membership.shared.hasPlus {
                    debriefSection
                }

                // Brand new: three things to say. Then, once, what the top card is for.
                if freshStart && store.items.isEmpty && store.habits.isEmpty {
                    Section { HomeStarterCard() }
                        .listRowBackground(Theme.surface)
                } else if freshStart && !homeHintSeen {
                    Section { FirstVisitHint(.home) }
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 16))
                }

                topCard(next: Today.next(store.items + store.phoneEvents, now: now), planning: planning)

                // 🏆 Running challenges: one tap logs today, one more adds the photo. Right
                // under the top card, so it never needs scrolling.
                ChallengeHomeSection(now: now)

                // Shared plans waiting on my vote (34.25).
                YourVoteSection()

                // Friends' events and occasions waiting on my answer (36.3).
                AnswerNeededSection(now: now)

                // My calendar: access off, a lost work calendar, or a plan whose event changed.
                CalendarChangeCard()

                // A calendar that sounds like work or school: asked once.
                CalendarAskCard()

                // Free day: "What are you in the mood for?" on its own. ✕ hides it until tomorrow.
                if shownArea.isEmpty || shownArea == Item.Area.personal.rawValue,
                   Ideas.showsCard(showMode, freeDay: WhatNowSheet.isFreeDay(store, now: now),
                                   hiddenToday: ideasHiddenDay == Habits.dayKey(now, calendar: .current)) {
                    WhatNowSheet(items: store.items, showsMoods: true, now: now, style: .card)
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

                suggestionCard(suggestions())

                comingUpSection(HomeFocus.comingUp(due: agenda.due, plans: plans), planning: planning)

                // What I asked friends to do (32.6): until they answer, then until it's done.
                if shownArea.isEmpty || shownArea == Item.Area.personal.rawValue {
                    WaitingOnFriendsSections(open: $openAsk)
                }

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
                                Label("To-dos · \(someday) with no date", systemImage: "checklist")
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
            // Room so the last row scrolls clear of the floating + (39.4, drawn in RootView).
            .contentMargins(.bottom, AddButton.floatingRoom, for: .scrollContent)
        }
        // "Plan with Angel" (47.1): close my profile (and Settings) for the Calendar.
        .onChange(of: AppRouter.shared.seeWithFriend) { _, id in
            guard id != nil else { return }
            showsYou = false
            showsSettings = false
        }
        .onChange(of: AppRouter.shared.showsWhatNow) { _, asked in
            guard asked else { return }
            AppRouter.shared.showsWhatNow = false
            showsWhatNow = true
        }
        .onChange(of: AppRouter.shared.addTap) { _, tap in
            if let tap, tap.screen == .home { adding = AddStart(kind: tap.kind) }
        }
        .task(id: store.items) {
            refreshInsight()
            catchUpTips()
        }
        .onAppear { catchUpTips() }
        .onChange(of: now) { refreshInsight() }
        .sheet(item: $openAsk) { ask in
            FriendAskPage(askId: ask.id)
        }
        .sheet(item: $editorTarget) { target in
            ItemEditorView(target: target)
                .environment(store)
        }
        .sheet(item: $adding) { start in
            AddView(start: start)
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
        .sheet(isPresented: $showsWhatNow) {
            WhatNowSheet(items: AreaFilter.apply(store.items, shownArea),
                         showsMoods: shownArea.isEmpty || shownArea == Item.Area.personal.rawValue, now: now)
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
            wakeItemIds: Set(WakeUpCenter.shared.wakes.map(\.itemId)),
            sharingFriend: friends.friends.first { $0.theirLevel != .none }?.displayName,
            friendCount: friends.friends.count,
            circleCount: store.circles.count,
            habitCount: store.habits.count,
            challengesShown: Challenges.shared.isShown)
        return Tips.pick(context, log: tipLog, now: now, calendar: .current)
    }

    /// Ticks off what I've clearly used already, and remembers my first day (no tips on it).
    private func catchUpTips() {
        var log = TipLog.load()
        if log.firstSeen == nil { log.firstSeen = Date() }
        log.used.formUnion(Tips.alreadyUsed(
            items: store.items, friends: friends.friends.count, places: myPlaces.count,
            wakes: WakeUpCenter.shared.wakes.count,
            pickedStyle: UserDefaults.standard.data(forKey: NotificationSettings.key) != nil,
            circles: store.circles.count, habits: store.habits.count,
            challenges: Challenges.shared.challenges.count))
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
        case .seeWith: TipOpener.seeWith()
        case .whatNow: showsWhatNow = true
        case .occasion: TipOpener.occasion()
        case .habits: AppRouter.shared.goTo = AppRouter.GoTo(place: .habits)
        case .newChallenge: AppRouter.shared.goTo = AppRouter.GoTo(place: .newChallenge)
        case .month: AppRouter.shared.goTo = AppRouter.GoTo(place: .month)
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
                        Text(brand: "Talk it through. wait. checks things off and learns what you like. Not now? Just tell wait. later.")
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
                        Text(brand: "Optional. wait. will plan around them and know what \"after work\" means. You can also just tell wait. or send a screenshot.")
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
        store.linkLines(for: item) + PlanLinks.lines(for: item, lists: store.lists, entries: store.entries)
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
                // The filter chips, and on a free day a small ✨ at the end: never in the way.
                let showsChips = areasOn && (AreaFilter.offered(store.items) || !areaFilter.isEmpty)
                let showsSparkle = Ideas.showsButton(showMode, freeDay: WhatNowSheet.isFreeDay(store, now: now))
                if showsChips || showsSparkle {
                    HStack(spacing: 8) {
                        if showsChips {
                            ChipPicker(
                                options: [""] + plateAreas.map(\.rawValue),
                                selection: Binding(get: { shownArea }, set: { areaFilter = $0 }),
                                label: { Item.Area(rawValue: $0)?.title ?? "All" })
                        }
                        if showsSparkle && !showsChips {
                            // On its own: a pill with words, where the filters would go (39.1).
                            WhatNowButton(wide: true) { showsWhatNow = true }
                                .padding(.leading, 12)
                        }
                        Spacer(minLength: 0)
                        if showsSparkle && showsChips {
                            WhatNowButton { showsWhatNow = true }
                                .padding(.trailing, 12)
                        }
                    }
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

    /// Up next: the next timed thing. Ideas only come from "✨ What should I do?".
    @ViewBuilder
    private func topCard(next: Item?, planning: SetupAnswers.Planning) -> some View {
        if let next {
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
        case insight(Patterns.Insight)
        case visit(PlanLinks.Visit)
        case hours
        case tagPlace(PlaceOffer)

        var id: String {
            switch self {
            case .insight(let insight): return "insight-" + insight.id
            case .visit(let visit): return "visit-" + visit.id
            case .hours: return "hours"
            case .tagPlace(let offer): return offer.id
            }
        }
    }

    private func suggestions() -> [Suggestion] {
        var list: [Suggestion] = []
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
            // A shared plan: who's going (34.25).
            if let plan = SharedPlans.shared.plan(forItem: item.id) {
                let others = plan.going.filter { $0.accountId != Account.shared.accountId }
                FaceStack(people: others.map { (id: $0.accountId ?? $0.id, name: $0.name) }, size: 22, limit: 3)
            }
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
