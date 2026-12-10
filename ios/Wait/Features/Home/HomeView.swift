import SwiftUI

/// "Your day": today's schedule and to-dos, upcoming plans, and what I'm waiting on.
struct HomeView: View {
    let now: Date

    @Environment(ItemStore.self) private var store
    @State private var editorTarget: ItemEditorView.Target?
    @State private var showsSettings = false
    @State private var showsDone = false
    /// The Someday pile: things with no time on purpose.
    @State private var showsSomeday = false
    /// What "Find times" just did, shown with Undo until I close it.
    @State private var picked: CaptureResult?
    /// Something wait. noticed (Patterns), one at a time.
    @State private var insight: Patterns.Insight?
    /// "Too much? Pick 3 for me."
    @State private var showsPickThree = false
    /// The evening I last talked through (or waved off): see Debrief.
    @AppStorage(Debrief.storageKey) private var debriefDay = ""
    /// "" = everything; "school" / "work" / "personal" = just that. See AreaFilter.
    @AppStorage(AreaFilter.storageKey) private var areaFilter = ""
    /// School & work tags on (Profile). Off: no chips, nothing filtered.
    @AppStorage(Areas.enabledKey) private var areasOn = false
    @State private var showsProfile = false
    /// "Add your work hours?" shown once (for people who had areas on before schedules).
    @AppStorage("hoursCardSeen") private var hoursCardSeen = false
    @State private var addsHours: Schedule?

    /// The area Home shows ("" = all). Always all while areas are off.
    private var shownArea: String { areasOn ? areaFilter : "" }

    private static let plansShown = 6

    var body: some View {
        let agenda = Agenda.build(from: AreaFilter.apply(store.items, shownArea), now: now)
        let plans = agenda.upcomingAll
        let someday = agenda.anytime.filter { !Slotting.needsTime($0) }.count
        let needingTimes = store.needingTimes.count

        NavigationStack {
            List {
                header(agenda)

                if let next = Today.next(store.items, now: now) {
                    upNext(next)
                }

                if let picked {
                    pickedSection(picked)
                } else if needingTimes > 0 {
                    findTimesSection(count: needingTimes)
                }

                if let visit = PlanLinks.visits(
                    items: store.items, lists: store.lists, entries: store.entries, now: now, calendar: .current).first {
                    visitSection(visit)
                }

                if let insight {
                    insightSection(insight)
                }

                if areasOn && !hoursCardSeen && store.schedules.isEmpty {
                    hoursSection
                }

                if Debrief.offers(now: now, handled: debriefDay) {
                    debriefSection
                }

                Section {
                    if agenda.today.isEmpty {
                        Text("Nothing on today ✨")
                            .foregroundStyle(Theme.secondaryText)
                            .listRowBackground(Theme.surface)
                    }
                    ForEach(Today.timeline(agenda.todaySchedule, now: now, calendar: .current)) { row in
                        switch row {
                        case .now:
                            NowLine(now: now)
                        case .item(let item, let past):
                            ScheduleRowView(item: item, now: now, links: past ? [] : links(for: item), isPast: past)
                                .itemRowActions(item, store: store) { editorTarget = .edit(item) }
                        }
                    }
                    ForEach(agenda.todayTodos) { item in
                        ItemRowView(item: item, now: now, showsDay: false, links: links(for: item)) {
                            ItemRowActions.toggleDone(item, store: store)
                        }
                        .itemRowActions(item, store: store) { editorTarget = .edit(item) }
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

                if !agenda.due.isEmpty {
                    Section {
                        ForEach(agenda.due) { item in
                            ItemRowView(item: item, now: now, showsDay: false) {
                                ItemRowActions.toggleDone(item, store: store)
                            }
                            .itemRowActions(item, store: store) { editorTarget = .edit(item) }
                        }
                    } header: {
                        SectionTitle("Due soon")
                    }
                }

                if !store.habits.isEmpty && (shownArea.isEmpty || shownArea == Item.Area.personal.rawValue) {
                    HabitsSection(now: now)
                }

                if !plans.isEmpty {
                    Section {
                        ForEach(plans.prefix(Self.plansShown)) { item in
                            PlanRowView(item: item, now: now, links: links(for: item))
                                .itemRowActions(item, store: store) { editorTarget = .edit(item) }
                        }
                    } header: {
                        SectionTitle("Upcoming")
                    } footer: {
                        if plans.count > Self.plansShown {
                            Text("+\(plans.count - Self.plansShown) more in Calendar")
                        }
                    }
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
        }
        .task(id: store.items) { refreshInsight() }
        .onChange(of: now) { refreshInsight() }
        .sheet(item: $editorTarget) { target in
            ItemEditorView(target: target)
                .environment(store)
        }
        .sheet(isPresented: $showsPickThree) {
            PickThreeView(now: Date())
                .environment(store)
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showsSomeday) {
            TodosView(now: now)
                .environment(store)
                .presentationDragIndicator(.visible)
        }
        .sheet(item: $addsHours) { schedule in
            ScheduleEditorView(schedule: schedule)
        }
        .sheet(isPresented: $showsProfile) {
            ProfileView()
                .environment(store)
        }
        .sheet(isPresented: $showsSettings) {
            SettingsView()
                .environment(store)
                .environment(SyncService.shared)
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
                        Text("Talk it through. wait. checks things off and learns what you like.")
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
        Section {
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
                HStack(spacing: 10) {
                    Button {
                        hoursCardSeen = true
                        addsHours = Schedule(name: "Work")
                    } label: {
                        Text("Set up now")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .background(Theme.primary, in: Capsule())
                            .foregroundStyle(Theme.onPrimary)
                    }
                    Button {
                        hoursCardSeen = true
                    } label: {
                        Text("Later")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .background(Theme.surfaceSecondary, in: Capsule())
                            .overlay(Capsule().strokeBorder(Theme.outline))
                            .foregroundStyle(Theme.text)
                    }
                }
                .buttonStyle(.plain)
            }
            .padding(.vertical, 4)
            .listRowBackground(Theme.complementary.opacity(0.35))
        }
    }

    private func insightSection(_ insight: Patterns.Insight) -> some View {
        Section {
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
                HStack(spacing: 10) {
                    if case .keepsMoving(let item, _) = insight.kind {
                        Button {
                            store.dismiss(insight)
                            editorTarget = .edit(item)
                        } label: {
                            Text("Pick a time")
                                .font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                                .background(Theme.primary, in: Capsule())
                                .foregroundStyle(Theme.onPrimary)
                        }
                        Button {
                            store.dismiss(insight)
                            store.drop(item)
                            Haptics.light()
                        } label: {
                            Text("Let it go")
                                .font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                                .background(Theme.surfaceSecondary, in: Capsule())
                                .overlay(Capsule().strokeBorder(Theme.outline))
                                .foregroundStyle(Theme.text)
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
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 10)
                                    .background(Theme.primary, in: Capsule())
                                    .foregroundStyle(Theme.onPrimary)
                            }
                        }
                        Button {
                            store.remember(insight)
                            Haptics.success()
                            refreshInsight()
                        } label: {
                            Text(insight.id.hasPrefix("hardclass-") ? "Give it more time" : "Remember it")
                                .font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                                .background(upcoming == nil ? Theme.primary : Theme.surfaceSecondary, in: Capsule())
                                .foregroundStyle(upcoming == nil ? Theme.onPrimary : Theme.text)
                        }
                    }
                    Button {
                        store.dismiss(insight)
                        refreshInsight()
                    } label: {
                        Text(insight.isNews ? "Nice" : "Not now")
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

    // MARK: - Lists meet plans

    /// "🛒 While you're there: conditioner, eggs" and "🧳 Pack: 5 things on Packing".
    private func links(for item: Item) -> [String] {
        PlanLinks.lines(for: item, lists: store.lists, entries: store.entries)
    }

    private func visitSection(_ visit: PlanLinks.Visit) -> some View {
        Section {
            VStack(alignment: .leading, spacing: 10) {
                Text("How was \(visit.entry.text)?")
                    .font(.body.weight(.semibold))
                Text("It was on \(visit.list.name).")
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondaryText)
                HStack(spacing: 10) {
                    Button {
                        store.finishVisit(visit, loved: true)
                        Haptics.success()
                    } label: {
                        Label("Loved it", systemImage: "heart.fill")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .background(Theme.primary, in: Capsule())
                            .foregroundStyle(Theme.onPrimary)
                    }
                    Button {
                        store.finishVisit(visit, loved: false)
                        Haptics.light()
                    } label: {
                        Text("It was fine")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .background(Theme.surfaceSecondary, in: Capsule())
                            .foregroundStyle(Theme.text)
                    }
                }
                .buttonStyle(.plain)
            }
            .padding(.vertical, 6)
            .listRowBackground(Theme.surface)
        }
    }

    // MARK: - Picking times

    private func findTimesSection(count: Int) -> some View {
        Section {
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
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(Theme.primary, in: Capsule())
                        .foregroundStyle(Theme.onPrimary)
                }
                .buttonStyle(.plain)
            }
            .padding(.vertical, 6)
            .listRowBackground(Theme.surface)
        }
    }

    private func pickedSection(_ result: CaptureResult) -> some View {
        Section {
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
            .padding(.vertical, 6)
            .listRowBackground(Theme.surface)
        }
    }

    // MARK: - Top

    private func header(_ agenda: Agenda) -> some View {
        Section {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("wait.")
                        .font(Theme.wordmark(size: 22))
                        .foregroundStyle(Theme.primary)
                    Spacer()
                    Button {
                        showsProfile = true
                    } label: {
                        Image(systemName: "person.crop.circle")
                            .font(.title3)
                            .foregroundStyle(Theme.text)
                            .padding(6)
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("Profile")
                    Button {
                        showsSettings = true
                    } label: {
                        Image(systemName: "gearshape")
                            .font(.title3)
                            .foregroundStyle(Theme.text)
                            .padding(6)
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("Settings")
                }
                HStack(alignment: .center, spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(Today.greeting(at: now, calendar: .current))
                            .font(.largeTitle.weight(.bold))
                            .foregroundStyle(Theme.text)
                            .minimumScaleFactor(0.7)
                            .lineLimit(1)
                        Text(now.formatted(.dateTime.weekday(.wide).month(.abbreviated).day())
                             + " · " + Today.summary(agenda))
                            .font(.subheadline)
                            .foregroundStyle(Theme.secondaryText)
                            .lineLimit(2)
                    }
                    Spacer(minLength: 0)
                    if let progress = Today.progress(agenda) {
                        ProgressRing(progress: progress)
                    }
                }
                if areasOn && (AreaFilter.offered(store.items) || !areaFilter.isEmpty) {
                    ChipPicker(
                        options: [""] + Item.Area.allCases.map(\.rawValue),
                        selection: $areaFilter,
                        label: { Item.Area(rawValue: $0)?.title ?? "All" })
                }
                // Only when there's enough on my plate for choosing to be the hard part.
                if PickThree.candidates(store.items, now: now, calendar: .current).count >= 3 {
                    Button {
                        showsPickThree = true
                    } label: {
                        Label("Too much? Pick 3 for me", systemImage: "sparkles")
                            .font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(Theme.primarySoft, in: Capsule())
                            .overlay(Capsule().strokeBorder(Theme.outline))
                            .foregroundStyle(Theme.onPrimarySoft)
                    }
                    .buttonStyle(.borderless)
                    .padding(.top, 2)
                }
            }
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: 8, leading: 4, bottom: 4, trailing: 0))
        }
    }

    /// "Up next · in 25 min": the next timed thing, with where and what to bring.
    private func upNext(_ item: Item) -> some View {
        Section {
            Button { editorTarget = .edit(item) } label: {
                HStack(spacing: 14) {
                    TimeTile(date: item.startAt ?? now)

                    VStack(alignment: .leading, spacing: 3) {
                        Text("Up next · " + Today.countdown(to: item.startAt ?? now, now: now))
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Theme.onComplementary)
                        Text(item.title)
                            .font(.headline)
                            .foregroundStyle(Theme.text)
                            .lineLimit(2)
                        if let place = item.location {
                            Text("📍 \(place)")
                                .font(.subheadline)
                                .foregroundStyle(Theme.secondaryText)
                                .lineLimit(1)
                        }
                        LinkLines(lines: links(for: item))
                    }
                    Spacer(minLength: 0)
                }
                .padding(.vertical, 4)
            }
            .buttonStyle(.plain)
            .listRowBackground(Theme.complementarySoft)
        }
    }
}
