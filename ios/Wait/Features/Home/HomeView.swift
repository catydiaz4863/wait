import SwiftUI

/// "Your day": today's schedule and to-dos, upcoming plans, and what I'm waiting on.
struct HomeView: View {
    let now: Date

    @Environment(ItemStore.self) private var store
    @State private var editorTarget: ItemEditorView.Target?
    @State private var showsSettings = false
    /// Which way I opened the chat. Passed in with the sheet itself, so the mic
    /// and photo buttons always open the right thing.
    @State private var capture: CaptureRequest?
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
            .safeAreaInset(edge: .bottom, spacing: 0) { captureBar }
        }
        .task(id: store.items) { refreshInsight() }
        .onChange(of: now) { refreshInsight() }
        .sheet(item: $editorTarget) { target in
            ItemEditorView(target: target)
                .environment(store)
        }
        .sheet(item: $capture) { request in
            CaptureView(start: request.start)
                .environment(store)
                .environment(SyncService.shared)
                .presentationDragIndicator(.visible)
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

    /// Pinned to the bottom like a message box: tap the bar to type, the photo
    /// to share a flyer or screenshot, the mic to talk.
    private var captureBar: some View {
        HStack(spacing: 8) {
            Button {
                capture = CaptureRequest(start: .typing)
            } label: {
                HStack {
                    Text("Tell me or ask me anything…")
                        .foregroundStyle(Theme.secondaryText)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 16)
                .frame(height: 46)
                .background(Theme.surface, in: Capsule())
                .overlay(Capsule().stroke(Theme.inputBorder))
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Type something to add, change or ask")

            Button {
                capture = CaptureRequest(start: .photos)
            } label: {
                Image(systemName: "photo")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(Theme.primary)
                    .frame(width: 46, height: 46)
                    .background(Theme.surfaceSecondary, in: Circle())
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Add from a photo or screenshot")

            Button {
                capture = CaptureRequest(start: .voice)
            } label: {
                Image(systemName: "mic.fill")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(Theme.onPrimary)
                    .frame(width: 46, height: 46)
                    .background(Theme.primary, in: Circle())
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Say something to add, change or ask")
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 8)
        .background(.bar)
    }
}

/// Opening the chat, and how.
struct CaptureRequest: Identifiable {
    let id = UUID()
    let start: CaptureView.Start
}

// MARK: - Rows

/// Today's schedule: time on the left, a brand-colored line, then the thing.
struct ScheduleRowView: View {
    let item: Item
    let now: Date
    /// Lines from my lists ("🛒 While you're there: conditioner").
    var links: [String] = []
    /// Already over: faded, above the now line.
    var isPast = false

    var body: some View {
        HStack(spacing: 12) {
            Text(ItemFormat.scheduleLabel(for: item))
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(Theme.primary)
                .frame(width: 76, alignment: .leading)
                .lineLimit(1)
                .minimumScaleFactor(0.8)

            RoundedRectangle(cornerRadius: 2)
                .fill(item.kind == .plan ? Theme.primary : Theme.primarySoft)
                .frame(width: 3)
                .frame(maxHeight: .infinity)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(item.title)
                        .font(.body.weight(.semibold))
                    if item.firmness == .locked {
                        Image(systemName: "lock.fill")
                            .font(.caption)
                            .foregroundStyle(Theme.urgent)
                            .accessibilityLabel("Can't miss")
                    }
                    RepeatMark(item: item)
                    AreaMark(item: item)
                }
                if let detail = detail {
                    Text(detail)
                        .font(.caption)
                        .foregroundStyle(Theme.secondaryText)
                }
                LinkLines(lines: links)
            }
            Spacer(minLength: 0)
        }
        .fixedSize(horizontal: false, vertical: true)  // the line matches the text's height
        .padding(.vertical, 4)
        .opacity(isPast ? 0.45 : 1)
    }

    private var detail: String? {
        var parts: [String] = []
        if let place = item.location { parts.append("📍 \(place)") }
        if item.timePrecision == .exact, let end = item.endAt {
            parts.append("Until \(end.formatted(date: .omitted, time: .shortened))")
        }
        if item.timePrecision == .range, let range = ItemFormat.timeOfDay(for: item) {
            parts.append(range)
        }
        if item.importance == .must { parts.append("Must") }
        if item.firmness == .tentative { parts.append("Maybe") }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

/// An upcoming plan: date tile, title, time and how far away it is.
struct PlanRowView: View {
    let item: Item
    let now: Date
    var links: [String] = []

    var body: some View {
        HStack(spacing: 14) {
            DateTile(date: item.startAt ?? now)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(item.title)
                        .font(.body.weight(.semibold))
                        .lineLimit(2)
                    if item.firmness == .locked {
                        Image(systemName: "lock.fill")
                            .font(.caption)
                            .foregroundStyle(Theme.urgent)
                            .accessibilityLabel("Can't miss")
                    }
                    RepeatMark(item: item)
                    AreaMark(item: item)
                }
                Text(subtitle)
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondaryText)
                LinkLines(lines: links)
            }
            Spacer(minLength: 0)
            if item.firmness == .tentative {
                Pill(text: "Maybe", tentative: true)
            }
        }
        .padding(.vertical, 2)
    }

    private var subtitle: String {
        let when = item.startAt.map { ItemFormat.relativeDay($0, now: now) }
        return [ItemFormat.timeOfDay(for: item), when, item.location.map { "📍 \($0)" }]
            .compactMap { $0 }.joined(separator: " · ")
    }
}

/// The "now" line in today's timeline.
struct NowLine: View {
    let now: Date

    var body: some View {
        HStack(spacing: 8) {
            Text(now.formatted(date: .omitted, time: .shortened))
                .font(.caption.weight(.bold))
                .monospacedDigit()
                .foregroundStyle(Theme.now)
                .frame(width: 76, alignment: .leading)
            Circle().fill(Theme.now).frame(width: 7, height: 7)
            Rectangle().fill(Theme.now.opacity(0.7)).frame(height: 1.5)
        }
        .listRowBackground(Theme.surface)
        .listRowSeparator(.hidden)
        .accessibilityLabel("Now, \(now.formatted(date: .omitted, time: .shortened))")
    }
}

/// "3 of 5 done" as a ring.
struct ProgressRing: View {
    let progress: Today.Progress

    var body: some View {
        ZStack {
            Circle().stroke(Theme.surfaceSecondary, lineWidth: 6)
            Circle()
                .trim(from: 0, to: progress.fraction)
                .stroke(Theme.primary, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.snappy, value: progress.fraction)
            VStack(spacing: 0) {
                Text("\(progress.done)/\(progress.total)")
                    .font(.subheadline.weight(.bold))
                    .monospacedDigit()
                Text("done")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(Theme.secondaryText)
            }
        }
        .frame(width: 58, height: 58)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(progress.label)
    }
}

/// Small accent lines under a row, from my lists.
struct LinkLines: View {
    let lines: [String]

    var body: some View {
        ForEach(lines, id: \.self) { line in
            Text(line)
                .font(.caption.weight(.medium))
                .foregroundStyle(Theme.onComplementary)
                .lineLimit(2)
        }
    }
}

/// Something I'm waiting on or that's owed, with a status pill.
struct WaitingRowView: View {
    let item: Item
    let now: Date

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(item.title)
                    .font(.body.weight(.semibold))
                Text(subtitle)
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondaryText)
            }
            Spacer(minLength: 8)
            Pill(text: item.kind == .money ? "Owed" : "Waiting", strong: item.kind == .money)
        }
        .padding(.vertical, 2)
    }

    private var subtitle: String {
        if let who = item.waitingOn, !who.isEmpty { return "On \(who)" }
        if let next = item.nextCheckAt { return "Checking back \(ItemFormat.shortDay(next, now: now))" }
        return "Since \(ItemFormat.shortDay(item.createdAt, now: now))"
    }
}

/// The clock time of "Up next", in my phone's 12/24-hour setting: "7:30" over "PM", or "19:30".
struct TimeTile: View {
    let date: Date

    var body: some View {
        let parts = date.formatted(date: .omitted, time: .shortened)
            .split(whereSeparator: \.isWhitespace).map(String.init)
        let clock = parts.first { $0.contains(where: \.isNumber) } ?? ""
        let marker = parts.filter { !$0.contains(where: \.isNumber) }.joined(separator: " ")
        VStack(spacing: 1) {
            Text(clock)
                .font(.system(.title3, design: .rounded).weight(.bold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            if !marker.isEmpty {
                Text(marker.uppercased())
                    .font(.caption2.weight(.heavy))
                    .opacity(0.8)
            }
        }
        .foregroundStyle(Theme.onComplementary)
        .padding(.horizontal, 6)
        .frame(width: 70, height: 58)
        .background(Theme.complementary, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.outline))
    }
}
