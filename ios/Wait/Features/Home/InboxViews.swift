import SwiftUI

/// What I've done with the inbox on this phone: Later, read, and my own things I set aside.
@Observable
@MainActor
final class InboxState {
    static let shared = InboxState()

    private(set) var saved = Inbox.savedIds()
    private(set) var later = Inbox.laterIds()
    private(set) var read = Inbox.readIds()

    /// Everything waiting on me right now, most important first.
    func entries(store: ItemStore, friends: Friends, now: Date) -> [InboxEntry] {
        Inbox.entries(requests: friends.requests, invites: store.invites, asks: friends.asksToMe,
                      saved: store.items.filter { saved.contains($0.id) }, now: now, calendar: .current)
    }

    /// My own to-do, out of Do this now and into the inbox.
    func save(_ item: Item) {
        Inbox.save(item.id)
        saved = Inbox.savedIds()
    }

    func unsave(_ item: Item) {
        Inbox.unsave(item.id)
        saved = Inbox.savedIds()
    }

    /// Off Home's fold, still in the inbox.
    func putOff(_ entry: InboxEntry) {
        Inbox.later(entry.id)
        later = Inbox.laterIds()
    }

    func markAllRead(_ entries: [InboxEntry]) {
        Inbox.markRead(entries)
        read = Inbox.readIds()
        later = Inbox.laterIds()
    }

    func reload() {
        saved = Inbox.savedIds()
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
        case .saved: "Plan it"
        }
    }

    static func noTitle(_ entry: InboxEntry) -> String {
        switch entry.kind {
        case .request: "Not now"
        case .invite(let share): share.kind == .list ? "No thanks" : "Can't make it"
        case .ask: "No thanks"
        case .saved: "Take it out"
        }
    }

    /// Who it's from, for the face and the small line.
    static func person(_ entry: InboxEntry) -> Friends.Friend? {
        switch entry.kind {
        case .request(let friend): friend
        case .invite(let share): share.inviter.map { Friends.Friend(id: $0.id, name: $0.name) }
        case .ask(let ask): Friends.Friend(id: ask.person, name: ask.name)
        case .saved: nil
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
        case .saved(let item):
            let when = (item.startAt ?? item.dueAt).map {
                item.timePrecision == .exact
                    ? $0.formatted(date: .omitted, time: .shortened)
                    : $0.formatted(.dateTime.weekday(.abbreviated))
            }
            return [entry.mustHappen ? "Has to happen" : "Saved for later", when].compactMap { $0 }.joined(separator: " · ")
        }
    }

    /// Throws for a friend's thing when the backend can't be reached.
    static func answer(_ entry: InboxEntry, yes: Bool, plan: (Item) -> Void) async throws {
        let friends = Friends.shared
        switch entry.kind {
        case .request(let friend):
            if yes { try await friends.accept(friend) } else { try await friends.decline(friend) }
        case .invite(let share):
            try await friends.answer(share, going: yes)
        case .ask(let ask):
            try await friends.answerAsk(ask, add: yes)
        case .saved(let item):
            InboxState.shared.unsave(item)
            if yes { plan(item) }
        }
    }
}

/// One line in the fold or the inbox: face, who and what, a yes button and an X.
struct InboxRow: View {
    let entry: InboxEntry
    var onPlan: (Item) -> Void
    /// Off Home's fold (swipe right).
    var onLater: (() -> Void)?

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
        busy = true
        Task {
            do {
                try await InboxActions.answer(entry, yes: yes, plan: onPlan)
                if yes { Haptics.success() } else { Haptics.tap() }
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
    var onPlan: (Item) -> Void
    var onOpenInbox: () -> Void

    @State private var inbox = InboxState.shared
    @AppStorage("inboxFoldOpen") private var open = false

    var body: some View {
        if !entries.isEmpty {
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

                if open {
                    ForEach(top) { entry in
                        InboxRow(entry: entry, onPlan: onPlan) {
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

    /// Up to 3 faces, one per person; my own things show a clock.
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

/// The bell: everything waiting, sorted by what matters. Slides up halfway so the day stays in view.
struct InboxSheet: View {
    @Environment(ItemStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let now: Date

    @State private var inbox = InboxState.shared
    @State private var friends = Friends.shared
    @State private var editing: Item?
    @State private var asksNoToAll = false
    @State private var problem: String?

    var body: some View {
        let entries = inbox.entries(store: store, friends: friends, now: now)
        NavigationStack {
            List {
                if entries.isEmpty {
                    Section {
                        Text("All caught up ✨ Nothing's waiting on you.")
                            .foregroundStyle(Theme.secondaryText)
                    }
                    .listRowBackground(Theme.surface)
                }
                ForEach(InboxEntry.Group.allCases, id: \.self) { group in
                    let rows = entries.filter { $0.group == group }
                    if !rows.isEmpty {
                        Section {
                            ForEach(rows) { entry in
                                InboxRow(entry: entry, onPlan: { editing = $0 }) {
                                    withAnimation { inbox.putOff(entry) }
                                }
                            }
                        } header: {
                            SectionTitle(group.title)
                        }
                        .listRowBackground(Theme.surface)
                    }
                }
                if entries.count > 1 {
                    Section {
                        Button("Say no to all…", role: .destructive) { asksNoToAll = true }
                            .frame(maxWidth: .infinity)
                    }
                    .listRowBackground(Color.clear)
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle("Inbox")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    // Only the red number goes. Everything stays here, and nobody is told.
                    Button("Mark all read") { inbox.markAllRead(entries) }
                        .disabled(Inbox.unread(entries, read: inbox.read) == 0)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .alert("Say no to everything?", isPresented: $asksNoToAll) {
                Button("Say no to all \(entries.count)", role: .destructive) { sayNoToAll(entries) }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text(noToAllMessage(entries))
            }
            .alert("Hmm", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(problem ?? "")
            }
            .sheet(item: $editing) { item in
                ItemEditorView(target: .edit(item))
                    .environment(store)
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    /// Names who will be told, so nobody is turned down by surprise.
    private func noToAllMessage(_ entries: [InboxEntry]) -> String {
        var seen = Set<String>()
        let told = entries.compactMap(InboxActions.person).filter { seen.insert($0.id).inserted }.map(\.displayName)
        let mine = entries.contains { if case .saved = $0.kind { true } else { false } }
        var parts: [String] = []
        if !told.isEmpty {
            parts.append("\(ListFormatter.localizedString(byJoining: told)) will see you said no.")
        }
        if mine { parts.append("Your own saved things just leave the inbox. Nobody is told.") }
        return parts.joined(separator: " ")
    }

    private func sayNoToAll(_ entries: [InboxEntry]) {
        Task {
            var failed = 0
            for entry in entries {
                do { try await InboxActions.answer(entry, yes: false, plan: { _ in }) } catch { failed += 1 }
            }
            if failed > 0 {
                problem = failed == 1 ? "1 didn't go through. Try it again in a bit." : "\(failed) didn't go through. Try them again in a bit."
            }
            Haptics.tap()
        }
    }
}
