import SwiftUI

/// What I've done with the inbox on this phone: Later and read.
@Observable
@MainActor
final class InboxState {
    static let shared = InboxState()

    private(set) var later = Inbox.laterIds()
    private(set) var read = Inbox.readIds()

    /// The faint pill above the tabs: what I just did, with Undo, for a few seconds.
    struct Undo: Identifiable, Equatable {
        enum Kind: Equatable { case no, later }
        let id = UUID()
        let kind: Kind
        let entries: [InboxEntry]
        let text: String

        static func == (a: Undo, b: Undo) -> Bool { a.id == b.id }
    }

    private(set) var undo: Undo?
    /// A note in the same pill when a no didn't go through.
    private(set) var notice: String?
    /// No's waiting out the pill. Hidden here, and nobody is told until it's gone.
    private(set) var pendingNo: Set<String> = []
    /// How long the pill stays. Tests make it short.
    var seconds: Double = 3
    private var timer: Task<Void, Never>?
    /// Tells the friend no. Tests swap it.
    var sendNo: (InboxEntry) async throws -> Void = { try await InboxActions.answer($0, yes: false) }

    init() {
        // My own to-dos used to go here; they're back on Home now.
        UserDefaults.standard.removeObject(forKey: Inbox.oldSavedKey)
    }

    /// Everything waiting on me right now, most important first.
    func entries(store: ItemStore, friends: Friends, now: Date) -> [InboxEntry] {
        // Event invites have their own card up top: ⏳ Answer needed (36.3).
        Inbox.entries(requests: friends.requests, invites: store.invites.filter { $0.kind != .event }, asks: friends.asksToMe,
                      sees: friends.freeAsks.compactMap { ask in friends.friend(ask.id).map { (ask, $0) } },
                      challenges: Challenges.shared.isShown ? Challenges.shared.invites : [],
                      now: now, calendar: .current)
            .filter { !pendingNo.contains($0.id) }
    }

    /// Bumped when news is swiped away, so the inbox redraws.
    private(set) var newsRev = 0

    /// Friends' answers to my plans and asks, from the last 2 days. Nothing to do.
    func news(store: ItemStore, friends: Friends, now: Date) -> [InboxNews] {
        _ = newsRev
        let challenges = Challenges.shared
        return Inbox.news(Inbox.newsCandidates(shares: store.shares, asksFromMe: friends.asksFromMe,
                                               challenges: challenges.isShown ? challenges.challenges : [],
                                               me: challenges.myId),
                          now: now)
    }

    func clearNews(_ news: InboxNews) {
        Inbox.clearNews(news.id)
        newsRev += 1
    }

    /// Say no, but wait out the pill first so Undo means nobody ever hears about it.
    func sayNo(_ entries: [InboxEntry]) {
        guard !entries.isEmpty else { return }
        finishNow()
        pendingNo.formUnion(entries.map(\.id))
        let text = entries.count == 1
            ? "Said no to \(Inbox.title(entries[0]))"
            : "Said no to all \(entries.count)"
        show(Undo(kind: .no, entries: entries, text: text))
    }

    /// Off Home's fold, still in the inbox.
    func putOff(_ entry: InboxEntry) {
        finishNow()
        Inbox.later(entry.id)
        later = Inbox.laterIds()
        show(Undo(kind: .later, entries: [entry], text: "\(Inbox.title(entry)) moved to the inbox"))
    }

    /// Tapped Undo: the no is never sent, and Later goes back on the fold.
    func undoLast() {
        guard let undo else { return }
        timer?.cancel()
        timer = nil
        switch undo.kind {
        case .no: pendingNo.subtract(undo.entries.map(\.id))
        case .later:
            for entry in undo.entries { Inbox.unlater(entry.id) }
            later = Inbox.laterIds()
        }
        self.undo = nil
    }

    /// The pill's time is up (or something new came along): send what's waiting.
    func finishNow() {
        timer?.cancel()
        timer = nil
        guard let undo else { return }
        self.undo = nil
        guard undo.kind == .no else { return }
        Task { await send(undo.entries) }
    }

    private func show(_ next: Undo) {
        notice = nil
        undo = next
        // VoiceOver needs time to read the pill and find Undo.
        let wait = UIAccessibility.isVoiceOverRunning ? max(seconds, 8) : seconds
        timer = Task { [weak self] in
            try? await Task.sleep(for: .seconds(wait))
            guard !Task.isCancelled, let self, self.undo == next else { return }
            self.finishNow()
        }
    }

    private func send(_ entries: [InboxEntry]) async {
        var failed = 0
        for entry in entries {
            do { try await sendNo(entry) } catch { failed += 1 }
            pendingNo.remove(entry.id)
        }
        guard failed > 0 else { return }
        // Back in the list, so it can be tried again.
        let note = failed == 1 ? "1 didn't go through. Try again in a bit." : "\(failed) didn't go through. Try again in a bit."
        notice = note
        try? await Task.sleep(for: .seconds(seconds))
        if notice == note { notice = nil }
    }

    func markAllRead(_ entries: [InboxEntry]) {
        Inbox.markRead(entries)
        read = Inbox.readIds()
        later = Inbox.laterIds()
    }

    func reload() {
        timer?.cancel()
        timer = nil
        undo = nil
        notice = nil
        pendingNo = []
        later = Inbox.laterIds()
        read = Inbox.readIds()
    }
}

/// Yes, no, or later on one entry. Friends hear about yes and no; Later stays on this phone.
@MainActor
enum InboxActions {
    static func yesTitle(_ entry: InboxEntry) -> String {
        switch entry.kind {
        case .request: "Accept"
        case .invite(let share): share.kind == .list ? "Join" : "Going"
        case .ask: "Add it"
        case .see: "Choose"
        case .challenge: "See it"
        }
    }

    static func noTitle(_ entry: InboxEntry) -> String {
        switch entry.kind {
        case .request: "Not now"
        case .invite(let share): share.kind == .list ? "No thanks" : "Can't make it"
        case .ask: "No thanks"
        case .see: "Not now"
        case .challenge: "No thanks"
        }
    }

    /// Who it's from, for the face and the small line.
    static func person(_ entry: InboxEntry) -> Friends.Friend? {
        switch entry.kind {
        case .request(let friend): friend
        case .invite(let share): share.inviter.map { Friends.Friend(id: $0.id, name: $0.name) }
        case .ask(let ask): Friends.Friend(id: ask.person, name: ask.name)
        case .see(_, let friend): friend
        case .challenge(let challenge): Friends.Friend(id: challenge.host, name: challenge.hostName)
        }
    }

    /// "Sam asked you · today", "Maya · Sun 8:00 PM", "Has to happen · 3:30 PM"
    static func subtitle(_ entry: InboxEntry) -> String {
        switch entry.kind {
        case .request: return "Wants to be friends"
        case .invite(let share):
            let from = share.inviter?.displayName ?? "A friend"
            if share.kind == .list { return "\(from) · a shared list" }
            return [from, share.event?.whenText()].compactMap { $0 }.joined(separator: " · ")
        case .ask(let ask):
            return ["\(ask.name) asked you", ask.whenText()].compactMap { $0 }.joined(separator: " · ")
        case .see(_, let friend):
            return "👀 Now they see \(friend.myLevel.short.lowercased())"
        case .challenge(let challenge):
            return "🏆 \(challenge.hostName) challenged you · \(challenge.whenText)"
        }
    }

    /// Throws for a friend's thing when the backend can't be reached.
    static func answer(_ entry: InboxEntry, yes: Bool) async throws {
        let friends = Friends.shared
        switch entry.kind {
        case .request(let friend):
            if yes {
                try await friends.accept(friend)
                // One question: what can they see of my calendar (40.6)?
                AppRouter.shared.freeQuestion = friend.id
            } else {
                try await friends.decline(friend)
            }
        case .invite(let share):
            try await friends.answer(share, going: yes)
        case .ask(let ask):
            try await friends.answerAsk(ask, add: yes)
        case .see(let ask, _):
            // Choose opens the sheet (40.9), where they see what the friend would get.
            if yes { AppRouter.shared.freeAsk = ask.id } else { try await friends.answer(ask, .notnow) }
        case .challenge(let challenge):
            // See it opens the challenge, where they pick their goal and habit. No thanks is quiet.
            if yes { AppRouter.shared.openChallenge = OpenChallenge(id: challenge.id) }
            else { try await Challenges.shared.answer(challenge, join: false) }
        }
    }
}

/// One line in the fold or the inbox: face, who and what, a yes button and an X.
struct InboxRow: View {
    let entry: InboxEntry
    /// Off Home's fold (swipe right).
    var onLater: (() -> Void)?
    /// Opens a challenge from inside the inbox sheet, which can't show the app's own sheet on top.
    var onOpenChallenge: ((String) -> Void)?

    @State private var busy = false
    @State private var problem: String?

    var body: some View {
        HStack(spacing: 12) {
            face
            VStack(alignment: .leading, spacing: 2) {
                Text(InboxActions.subtitle(entry))
                    .font(.caption)
                    .foregroundStyle(Theme.secondaryText)
                    .lineLimit(1)
                Text(Inbox.title(entry))
                    .font(.body.weight(.semibold))
                    .lineLimit(2)
            }
            Spacer(minLength: 4)
            Button {
                act(yes: true)
            } label: {
                Text(InboxActions.yesTitle(entry))
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 14)
                    .frame(minHeight: 36)
                    .background(Theme.primary, in: Capsule())
                    .foregroundStyle(Theme.onPrimary)
            }
            .buttonStyle(.borderless)
            .disabled(busy)
            Button {
                act(yes: false)
            } label: {
                Image(systemName: "xmark")
                    .font(.footnote.weight(.bold))
                    .frame(width: 36, height: 36)
                    .background(Theme.primarySoft, in: Circle())
                    .foregroundStyle(Theme.onPrimarySoft)
            }
            .buttonStyle(.borderless)
            .disabled(busy)
            .accessibilityLabel(InboxActions.noTitle(entry))
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .contain)
        // Right: later. Left: no thanks. Like Mail.
        .swipeActions(edge: .leading, allowsFullSwipe: true) {
            if let onLater {
                Button {
                    Haptics.light()
                    onLater()
                } label: {
                    Label("Later", systemImage: "clock")
                }
                .tint(Theme.primary)
            }
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
            Button(role: .destructive) {
                act(yes: false)
            } label: {
                Label(InboxActions.noTitle(entry), systemImage: "xmark")
            }
        }
        .alert("Hmm", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(problem ?? "")
        }
    }

    @ViewBuilder private var face: some View {
        if let person = InboxActions.person(entry) {
            Avatar(name: person.displayName, id: person.id, size: 36)
        } else {
            Image(systemName: entry.mustHappen ? "exclamationmark" : "clock")
                .font(.subheadline.weight(.bold))
                .frame(width: 36, height: 36)
                .background(Theme.primarySoft, in: Circle())
                .foregroundStyle(Theme.onPrimarySoft)
                .accessibilityHidden(true)
        }
    }

    private func act(yes: Bool) {
        guard yes else {
            Haptics.tap()
            withAnimation { InboxState.shared.sayNo([entry]) }
            return
        }
        if case .challenge(let challenge) = entry.kind, let onOpenChallenge {
            Haptics.light()
            onOpenChallenge(challenge.id)
            return
        }
        busy = true
        Task {
            do {
                try await InboxActions.answer(entry, yes: yes)
                Haptics.success()
            } catch {
                problem = error.localizedDescription
            }
            busy = false
        }
    }
}

/// Home's one line: "5 waiting for you". Tap it to fold open the top 3.
struct InboxFold: View {
    let entries: [InboxEntry]
    var onOpenInbox: () -> Void

    @State private var inbox = InboxState.shared
    @AppStorage("inboxFoldOpen") private var open = false
    /// Bumped when I swipe the line away.
    @State private var hiddenRev = 0

    var body: some View {
        let _ = hiddenRev
        if !entries.isEmpty, Inbox.foldShows(entries) {
            let top = Inbox.top(entries, later: inbox.later)
            Section {
                Button {
                    withAnimation(.snappy) { open.toggle() }
                    Haptics.light()
                } label: {
                    HStack(spacing: 12) {
                        faces
                        VStack(alignment: .leading, spacing: 2) {
                            Text(entries.count == 1 ? "1 waiting for you" : "\(entries.count) waiting for you")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(Theme.text)
                            if let first = Inbox.firstUp(entries) {
                                Text(first)
                                    .font(.caption)
                                    .foregroundStyle(Theme.secondaryText)
                                    .lineLimit(1)
                            }
                        }
                        Spacer(minLength: 0)
                        Image(systemName: open ? "chevron.up" : "chevron.down")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(Theme.secondaryText)
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint(open ? "Folds it shut" : "Shows the ones that matter most")
                // Swipe it away: back when something new comes in. The bell still has it all.
                .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                    Button { hide() } label: { Label("Hide", systemImage: "eye.slash") }
                        .tint(Theme.secondaryText)
                }
                .swipeActions(edge: .leading, allowsFullSwipe: true) {
                    Button { hide() } label: { Label("Hide", systemImage: "eye.slash") }
                        .tint(Theme.secondaryText)
                }
                .accessibilityAction(named: "Hide until something new") { hide() }

                if open {
                    ForEach(top) { entry in
                        InboxRow(entry: entry) {
                            withAnimation { inbox.putOff(entry) }
                        }
                    }
                    Button(action: onOpenInbox) {
                        Text(entries.count > top.count ? "See all \(entries.count) in the inbox ›" : "Open the inbox ›")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity, minHeight: 36)
                    }
                    .buttonStyle(.borderless)
                    .foregroundStyle(Theme.primary)
                }
            }
            .listRowBackground(Theme.surface)
        }
    }

    private func hide() {
        Inbox.hideFold(entries)
        withAnimation { open = false; hiddenRev += 1 }
        Haptics.light()
    }

    /// Up to 3 faces, one per person.
    private var faces: some View {
        var seen = Set<String>()
        let people = entries.compactMap(InboxActions.person).filter { seen.insert($0.id).inserted }.prefix(3)
        return HStack(spacing: -10) {
            if people.isEmpty {
                Image(systemName: "tray")
                    .frame(width: 30, height: 30)
                    .background(Theme.primarySoft, in: Circle())
                    .foregroundStyle(Theme.onPrimarySoft)
            }
            ForEach(Array(people)) { person in
                Avatar(name: person.displayName, id: person.id, size: 30)
                    .overlay(Circle().strokeBorder(Theme.surface, lineWidth: 2))
            }
        }
        .accessibilityHidden(true)
    }
}

/// The bell: Activity. What's waiting on me on top, then everything that happened in the
/// last 30 days (Today, This week, Earlier), each line opening what it's about. Like
/// Instagram's. Slides up halfway so the day stays in view.
struct InboxSheet: View {
    @Environment(ItemStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let now: Date

    @State private var inbox = InboxState.shared
    @State private var friends = Friends.shared
    @State private var feed = ActivityFeed.shared
    @State private var asksNoToAll = false
    @State private var filter = ActivityHistory.Filter.all
    /// When I last closed it, for the dots. Read once, so the dots stay while I look.
    @State private var seenAt = ActivityHistory.seenAt()
    /// Opened from here: on top of the inbox, so closing it comes back here.
    @State private var openedChallenge: OpenChallenge?
    @State private var openedPlan: OpenPlan?
    @State private var openedList: ChatLink?
    @State private var openedEvent: ItemEditorView.Target?

    var body: some View {
        let entries = inbox.entries(store: store, friends: friends, now: now)
        let shown = entries.filter { ActivityHistory.shows(filter, $0) }
        NavigationStack {
            List {
                chips
                waiting(shown)
                if feed.hasLoaded {
                    history
                } else {
                    news
                }
                if shown.count > 1 {
                    Section {
                        Button("Say no to all…", role: .destructive) { asksNoToAll = true }
                            .frame(maxWidth: .infinity)
                    }
                    .listRowBackground(Color.clear)
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle("Activity")
            .navigationBarTitleDisplayMode(.inline)
            .refreshable { await LiveRefresh.now() }
            .task { await feed.load() }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    // Only the red number and the dots go. Everything stays here, and nobody is told.
                    Button("Mark all read") {
                        inbox.markAllRead(entries)
                        ActivityHistory.markSeen()
                        seenAt = ActivityHistory.seenAt()
                    }
                    .disabled(Inbox.unread(entries, read: inbox.read) == 0 && !hasDots)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .alert("Say no to everything?", isPresented: $asksNoToAll) {
                Button("Say no to all \(shown.count)", role: .destructive) { sayNoToAll(shown) }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text(noToAllMessage(shown))
            }
        }
        .overlay(alignment: .bottom) { UndoPill().padding(.bottom, 12) }
        .sheet(item: $openedChallenge) { challenge in
            ChallengeView(id: challenge.id)
                .environment(store)
        }
        .sheet(item: $openedPlan) { plan in
            PlanView(planId: plan.id)
        }
        .sheet(item: $openedList) { link in
            ChatLinkSheet(link: link) { openedList = nil }
                .environment(store)
        }
        .sheet(item: $openedEvent) { target in
            ItemEditorView(target: target)
                .environment(store)
        }
        // Closing it: what's here now has been seen, so the dots go next time.
        .onDisappear { if feed.hasLoaded { ActivityHistory.markSeen() } }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    // MARK: - Parts

    private var chips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(ActivityHistory.Filter.allCases) { chip in
                    Button {
                        Haptics.light()
                        withAnimation(.snappy) { filter = chip }
                    } label: {
                        Text(chip.title)
                            .font(.subheadline.weight(filter == chip ? .semibold : .regular))
                            .padding(.horizontal, 12)
                            .frame(minHeight: 32)
                            .background(filter == chip ? Theme.primary : Theme.surface, in: Capsule())
                            .foregroundStyle(filter == chip ? Theme.onPrimary : Theme.text)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(filter == chip ? .isSelected : [])
                }
            }
            .padding(.horizontal, 2)
        }
        .listRowBackground(Color.clear)
        .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
    }

    @ViewBuilder private func waiting(_ entries: [InboxEntry]) -> some View {
        if entries.isEmpty {
            Section {
                Text(filter == .all ? "All caught up ✨ Nothing's waiting on you." : "Nothing here is waiting on you.")
                    .foregroundStyle(Theme.secondaryText)
            } header: {
                SectionTitle("Waiting on you")
            }
            .listRowBackground(Theme.surface)
        }
        ForEach(InboxEntry.Group.allCases, id: \.self) { group in
            let rows = entries.filter { $0.group == group }
            if !rows.isEmpty {
                Section {
                    ForEach(rows) { entry in
                        InboxRow(entry: entry, onLater: {
                            withAnimation { inbox.putOff(entry) }
                        }, onOpenChallenge: { openedChallenge = OpenChallenge(id: $0) })
                    }
                } header: {
                    SectionTitle(group.title)
                }
                .listRowBackground(Theme.surface)
            }
        }
    }

    private var listIds: Set<String> { Set(store.lists.map(\.id)) }
    /// Shared events and to-dos from friends both open by their item id.
    private var itemIds: Set<String> { Set(store.items.map(\.id)) }

    private var hasDots: Bool { feed.items.contains { ActivityHistory.isNew($0, seenAt: seenAt) } }

    /// Everything that happened, newest first.
    @ViewBuilder private var history: some View {
        let lists = listIds
        let things = itemIds
        let items = feed.items.filter { ActivityHistory.shows(filter, $0, listIds: lists) }
        let sections = ActivityHistory.sections(items, now: now, calendar: .current)
        if sections.isEmpty {
            Section {
                Text("When friends answer, join, comment or nudge you, it shows up here.")
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondaryText)
            }
            .listRowBackground(Theme.surface)
        }
        ForEach(sections) { group in
            Section {
                ForEach(group.rows) { item in
                    activityRow(item, link: ActivityHistory.link(item, listIds: lists, itemIds: things))
                }
            } header: {
                SectionTitle(group.section.title)
            } footer: {
                if group.id == sections.last?.id {
                    Text("Kept for 30 days. Doesn't add to the red number.")
                        .font(.caption)
                        .foregroundStyle(Theme.secondaryText)
                }
            }
        }
    }

    @ViewBuilder private func activityRow(_ item: ActivityItem, link: ActivityHistory.Link?) -> some View {
        let row = ActivityRow(item: item, now: now, isNew: ActivityHistory.isNew(item, seenAt: seenAt), opens: link != nil)
        if let link {
            Button { open(link) } label: { row }
                .buttonStyle(.plain)
                .listRowBackground(item.mine ? Theme.primarySoft.opacity(0.45) : Theme.surface)
        } else {
            row.listRowBackground(item.mine ? Theme.primarySoft.opacity(0.45) : Theme.surface)
        }
    }

    private func open(_ link: ActivityHistory.Link) {
        Haptics.light()
        switch link {
        case .challenge(let id): openedChallenge = OpenChallenge(id: id)
        case .plan(let id): openedPlan = OpenPlan(id: id)
        case .list(let id): openedList = .list(id)
        case .item(let id):
            if let item = store.items.first(where: { $0.id == id }) { openedEvent = .edit(item) }
        }
    }

    /// Before the server has a history (an older server): the last 2 days, worked out here.
    @ViewBuilder private var news: some View {
        let news = inbox.news(store: store, friends: friends, now: now)
        if !news.isEmpty, filter == .all || filter == .challenges {
            Section {
                ForEach(news) { item in
                    newsRow(item)
                        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                            Button {
                                withAnimation { inbox.clearNews(item) }
                            } label: {
                                Label("Clear", systemImage: "checkmark")
                            }
                            .tint(Theme.primary)
                        }
                }
            } header: {
                SectionTitle("News · nothing to do")
            } footer: {
                Text("Doesn't add to the red number. Clears itself after 2 days.")
                    .font(.caption)
                    .foregroundStyle(Theme.secondaryText)
            }
            .listRowBackground(Theme.surface)
        }
    }

    /// News about a challenge opens it; the rest has nothing to open yet.
    @ViewBuilder private func newsRow(_ item: InboxNews) -> some View {
        if let id = item.challengeId {
            Button { openedChallenge = OpenChallenge(id: id) } label: {
                NewsRow(news: item, now: now, opens: true)
            }
            .buttonStyle(.plain)
        } else {
            NewsRow(news: item, now: now)
        }
    }

    /// Names who will be told, so nobody is turned down by surprise.
    private func noToAllMessage(_ entries: [InboxEntry]) -> String {
        var seen = Set<String>()
        let told = entries.compactMap(InboxActions.person).filter { seen.insert($0.id).inserted }.map(\.displayName)
        var parts: [String] = []
        if !told.isEmpty {
            parts.append("\(ListFormatter.localizedString(byJoining: told)) will see you said no.")
        }
        return parts.joined(separator: " ")
    }

    private func sayNoToAll(_ entries: [InboxEntry]) {
        Haptics.tap()
        withAnimation { inbox.sayNo(entries) }
    }
}

/// Faint and quiet: "Said no to Trivia night · Undo", gone in 3 seconds.
struct UndoPill: View {
    @State private var inbox = InboxState.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            if let undo = inbox.undo {
                pill(undo.text, undo: true)
                    .id(undo.id)
                    .transition(reduceMotion ? .opacity : .opacity.combined(with: .move(edge: .bottom)))
            } else if let notice = inbox.notice {
                pill(notice, undo: false)
                    .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.25), value: inbox.undo)
        .animation(.easeOut(duration: 0.25), value: inbox.notice)
    }

    private func pill(_ text: String, undo: Bool) -> some View {
        HStack(spacing: 12) {
            Text(text)
                .font(.subheadline)
                .lineLimit(1)
                .foregroundStyle(.white.opacity(0.9))
            if undo {
                Button("Undo") {
                    Haptics.light()
                    withAnimation { inbox.undoLast() }
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.white)
                .frame(minHeight: 36)
                .accessibilityHint("Takes it back. Nobody is told.")
            }
        }
        .padding(.leading, 16)
        .padding(.trailing, undo ? 12 : 16)
        .frame(minHeight: 40)
        .background(Color.black.opacity(0.5), in: Capsule())
        .overlay(alignment: .bottom) {
            if undo {
                TimeLine(seconds: UIAccessibility.isVoiceOverRunning ? max(inbox.seconds, 8) : inbox.seconds)
                    .padding(.horizontal, 18)
            }
        }
        .padding(.horizontal, 24)
        .accessibilityElement(children: .combine)
    }
}

/// The thin line under the pill, shrinking as the seconds run out.
private struct TimeLine: View {
    let seconds: Double
    @State private var left: CGFloat = 1

    var body: some View {
        GeometryReader { geo in
            Capsule()
                .fill(.white.opacity(0.35))
                .frame(width: geo.size.width * left, height: 2)
        }
        .frame(height: 2)
        .padding(.bottom, 3)
        .onAppear { withAnimation(.linear(duration: seconds)) { left = 0 } }
        .accessibilityHidden(true)
    }
}


/// One line of the history: a face (or mine), what happened, when, and a chevron when it opens.
struct ActivityRow: View {
    let item: ActivityItem
    let now: Date
    /// Came in since I last closed the bell: a faint dot.
    var isNew = false
    var opens = false

    var body: some View {
        HStack(spacing: 10) {
            Circle()
                .fill(isNew ? Theme.primary : .clear)
                .frame(width: 7, height: 7)
                .accessibilityHidden(true)
            face
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.text)
                    .lineLimit(2)
                if !item.body.isEmpty {
                    Text(item.body)
                        .font(.caption)
                        .foregroundStyle(Theme.secondaryText)
                        .lineLimit(2)
                }
            }
            Spacer(minLength: 4)
            Text(when)
                .font(.caption)
                .foregroundStyle(Theme.secondaryText)
            if opens {
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Theme.secondaryText)
                    .accessibilityHidden(true)
            }
        }
        .padding(.vertical, 1)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityHint(Text(opens ? "Opens it" : ""))
        .accessibilityValue(Text(isNew ? "New" : ""))
    }

    @ViewBuilder private var face: some View {
        if let from = item.from, !item.mine {
            Avatar(name: from.name, id: from.id, size: 30)
        } else {
            Image(systemName: item.mine ? "person.fill" : "bell.fill")
                .font(.caption.weight(.bold))
                .frame(width: 30, height: 30)
                .background(Theme.primarySoft, in: Circle())
                .foregroundStyle(Theme.onPrimarySoft)
                .accessibilityHidden(true)
        }
    }

    /// "3:05 PM" today, "Fri", "Dec 12".
    private var when: String {
        let date = item.date
        let calendar = Calendar.current
        if calendar.isDate(date, inSameDayAs: now) { return date.formatted(date: .omitted, time: .shortened) }
        if ActivityHistory.section(date, now: now, calendar: calendar) == .thisWeek {
            return date.formatted(.dateTime.weekday(.abbreviated))
        }
        return date.formatted(.dateTime.month(.abbreviated).day())
    }
}

/// One quiet line of news: "👍 Angel is in for Secret Santa · 9:12 AM". No buttons.
struct NewsRow: View {
    let news: InboxNews
    let now: Date
    /// Tapping it opens what it's about: a small chevron says so.
    var opens = false

    var body: some View {
        HStack(spacing: 10) {
            Avatar(name: news.name, id: news.personId, size: 28)
            Text(sentence)
                .font(.subheadline)
                .foregroundStyle(Theme.secondaryText)
                .lineLimit(2)
            Spacer(minLength: 4)
            Text(when)
                .font(.caption)
                .foregroundStyle(Theme.secondaryText)
            if opens {
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Theme.secondaryText)
                    .accessibilityHidden(true)
            }
        }
        .padding(.vertical, 1)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    /// The name and what it's about in bold, the rest plain.
    private var sentence: AttributedString {
        var name = AttributedString(news.name)
        name.inlinePresentationIntent = .stronglyEmphasized
        var title = AttributedString(news.title)
        title.inlinePresentationIntent = .stronglyEmphasized
        return AttributedString("\(news.emoji) ") + name + AttributedString(" \(news.verb) ") + title
    }

    private var when: String {
        Calendar.current.isDate(news.when, inSameDayAs: now)
            ? news.when.formatted(date: .omitted, time: .shortened)
            : news.when.formatted(.relative(presentation: .named))
    }
}
