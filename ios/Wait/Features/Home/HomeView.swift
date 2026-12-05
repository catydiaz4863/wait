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

    private static let plansShown = 6

    var body: some View {
        let agenda = Agenda.build(from: store.items, now: now)
        let plans = agenda.upcomingAll
        let someday = agenda.anytime.filter { !Slotting.needsTime($0) }.count
        let needingTimes = store.needingTimes.count

        NavigationStack {
            List {
                header

                if let picked {
                    pickedSection(picked)
                } else if needingTimes > 0 {
                    findTimesSection(count: needingTimes)
                }

                if let visit = PlanLinks.visits(
                    items: store.items, lists: store.lists, entries: store.entries, now: now).first {
                    visitSection(visit)
                }

                Section {
                    if agenda.today.isEmpty {
                        Text("Nothing on today ✨")
                            .foregroundStyle(Theme.secondaryText)
                            .listRowBackground(Theme.surface)
                    }
                    ForEach(agenda.todaySchedule) { item in
                        ScheduleRowView(item: item, now: now, links: links(for: item))
                            .itemRowActions(item, store: store) { editorTarget = .edit(item) }
                    }
                    ForEach(agenda.todayTodos) { item in
                        ItemRowView(item: item, now: now, showsDay: false) {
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
        .sheet(isPresented: $showsSomeday) {
            TodosView(now: now)
                .environment(store)
                .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showsSettings) {
            SettingsView()
                .environment(store)
                .environment(SyncService.shared)
        }
    }

    // MARK: - Lists meet plans

    /// "🛒 While you're there: conditioner, eggs" and "🧳 Pack: 5 things on Packing".
    private func links(for item: Item) -> [String] {
        var lines = PlanLinks.errands(for: item, lists: store.lists, entries: store.entries).map { errands in
            "🛒 While you're there: " + PlanLinks.summary(errands.entries)
        }
        if let packing = PlanLinks.packing(for: item, lists: store.lists, entries: store.entries) {
            let count = packing.entries.count
            lines.append("🧳 Pack: \(count == 1 ? "1 thing" : "\(count) things") on \(packing.list.name)")
        }
        return lines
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
                            .background(Theme.accent, in: Capsule())
                            .foregroundStyle(Theme.onAccent)
                    }
                    Button {
                        store.finishVisit(visit, loved: false)
                        Haptics.light()
                    } label: {
                        Text("It was fine")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .background(Theme.chip, in: Capsule())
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
                        .background(Theme.accent, in: Capsule())
                        .foregroundStyle(Theme.onAccent)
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

    private var header: some View {
        Section {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("wait.")
                        .font(Theme.wordmark(size: 22))
                        .foregroundStyle(Theme.accent)
                    Text(now.formatted(.dateTime.weekday(.wide).month(.abbreviated).day()))
                        .font(.largeTitle.weight(.bold))
                        .foregroundStyle(Theme.text)
                        .minimumScaleFactor(0.7)
                        .lineLimit(1)
                }
                Spacer()
                Button {
                    showsSettings = true
                } label: {
                    Image(systemName: "gearshape")
                        .font(.title3)
                        .foregroundStyle(Theme.text)
                        .padding(8)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Settings")
            }
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: 8, leading: 4, bottom: 0, trailing: 0))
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
                .overlay(Capsule().stroke(Theme.text.opacity(0.08)))
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Type something to add, change or ask")

            Button {
                capture = CaptureRequest(start: .photos)
            } label: {
                Image(systemName: "photo")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(Theme.accent)
                    .frame(width: 46, height: 46)
                    .background(Theme.chip, in: Circle())
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Add from a photo or screenshot")

            Button {
                capture = CaptureRequest(start: .voice)
            } label: {
                Image(systemName: "mic.fill")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(Theme.onAccent)
                    .frame(width: 46, height: 46)
                    .background(Theme.accent, in: Circle())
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

    var body: some View {
        HStack(spacing: 12) {
            Text(ItemFormat.scheduleLabel(for: item))
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(Theme.accent)
                .frame(width: 76, alignment: .leading)
                .lineLimit(1)
                .minimumScaleFactor(0.8)

            RoundedRectangle(cornerRadius: 2)
                .fill(item.kind == .plan ? Theme.accent : Theme.brandSurface)
                .frame(width: 3)
                .frame(maxHeight: .infinity)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(item.title)
                        .font(.body.weight(.semibold))
                    if item.firmness == .locked {
                        Image(systemName: "lock.fill")
                            .font(.caption)
                            .foregroundStyle(Theme.accent)
                            .accessibilityLabel("Can't miss")
                    }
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
                            .foregroundStyle(Theme.accent)
                            .accessibilityLabel("Can't miss")
                    }
                }
                Text(subtitle)
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondaryText)
                LinkLines(lines: links)
            }
            Spacer(minLength: 0)
            if item.firmness == .tentative {
                Pill(text: "Maybe")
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

/// Small accent lines under a row, from my lists.
struct LinkLines: View {
    let lines: [String]

    var body: some View {
        ForEach(lines, id: \.self) { line in
            Text(line)
                .font(.caption.weight(.medium))
                .foregroundStyle(Theme.accent)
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
