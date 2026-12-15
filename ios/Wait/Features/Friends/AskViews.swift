import SwiftUI

/// In the chat: "Send to Angel? 📨 Call the landlord · Tomorrow 5:00", with what will
/// happen on their side. Nothing goes until I tap Send, and nothing lands on my list.
struct FriendAskSendCard: View {
    let draft: FriendAskDraft
    /// Not my friend on wait.: add it to my own list instead.
    var addToMine: (Item) -> Void = { _ in }

    @State private var friends = Friends.shared
    @State private var busy = false
    @State private var cancelled = false
    @State private var addedToMine = false
    @State private var problem: String?
    /// Who I picked in "Who's this for?", when the name didn't say.
    @State private var picked: Friends.Friend?
    @State private var picking = false

    var body: some View {
        let sent = friends.asksFromMe.first { $0.id == draft.id }
        let friend = picked ?? sent.flatMap { ask in friends.friend(ask.person) }
            ?? friends.friend(named: draft.friendName)
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Avatar(name: friend?.displayName ?? draft.friendName, id: friend?.id ?? draft.friendName)
                VStack(alignment: .leading, spacing: 2) {
                    Text(header(friend: friend, sent: sent))
                        .font(.footnote)
                        .foregroundStyle(Theme.secondaryText)
                    Text(draft.item.title)
                        .font(.body.weight(.semibold))
                    if let when = whenText {
                        Text(when)
                            .font(.footnote)
                            .foregroundStyle(Theme.secondaryText)
                    }
                }
            }
            if sent == nil && !cancelled && (friend == nil || picking) && !friends.friends.isEmpty && !addedToMine {
                whoPicker
            } else if addedToMine && sent == nil {
                Label("On your list", systemImage: "checkmark.circle.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.primary)
            } else if let friend {
                if let sent {
                    Label(sentText(sent, friend: friend), systemImage: "checkmark.circle.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.primary)
                } else if cancelled {
                    Text("Not sent")
                        .font(.subheadline)
                        .foregroundStyle(Theme.secondaryText)
                } else {
                    Text(friend.letsMeAdd == true ? "💕 Goes straight on their list" : "👋 \(friend.displayName) gets an ask first")
                        .font(.footnote.weight(.semibold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(Theme.primarySoft, in: Capsule())
                        .foregroundStyle(Theme.onPrimarySoft)
                    HStack(spacing: 10) {
                        pillButton("Send", prominent: true) { send(to: friend) }
                        pillButton("Cancel", prominent: false) {
                            Haptics.tap()
                            cancelled = true
                        }
                    }
                    if friends.friends.count > 1 {
                        Button("Not \(friend.displayName)?") {
                            Haptics.tap()
                            picking = true
                        }
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Theme.secondaryText)
                        .buttonStyle(.borderless)
                    }
                }
            } else if cancelled {
                Text("Not sent")
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondaryText)
            } else {
                Text("\(draft.friendName.capitalized) isn't your friend on wait. yet. Add your friend code in You, or keep it for yourself.")
                    .font(.footnote)
                    .foregroundStyle(Theme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
                pillButton("Add to my list", prominent: false) {
                    addToMine(draft.item)
                    addedToMine = true
                    Haptics.success()
                }
            }
            if let problem {
                Text(problem)
                    .font(.footnote)
                    .foregroundStyle(Theme.error)
            }
        }
        .padding(14)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .task { if friends.isAvailable && friends.friends.isEmpty { await friends.load() } }
    }

    /// "Who's this for?": my friends as buttons, closest to the name first.
    private var whoPicker: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Who's this for?")
                .font(.subheadline.weight(.semibold))
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(Friends.closest(to: draft.friendName, in: friends.friends).prefix(8)) { option in
                        Button {
                            Haptics.tap()
                            picked = option
                            picking = false
                        } label: {
                            HStack(spacing: 6) {
                                Avatar(name: option.displayName, id: option.id, size: 24)
                                Text(option.displayName)
                                    .font(.subheadline.weight(.semibold))
                            }
                            .padding(.leading, 4)
                            .padding(.trailing, 12)
                            .padding(.vertical, 4)
                            .background(Theme.primarySoft, in: Capsule())
                            .foregroundStyle(Theme.onPrimarySoft)
                        }
                        .buttonStyle(.borderless)
                    }
                }
            }
            HStack(spacing: 16) {
                Button("Add to my list instead") {
                    addToMine(draft.item)
                    addedToMine = true
                    Haptics.success()
                }
                Button("Cancel") {
                    Haptics.tap()
                    cancelled = true
                    picking = false
                }
                .foregroundStyle(Theme.secondaryText)
            }
            .font(.footnote.weight(.semibold))
            .buttonStyle(.borderless)
        }
    }

    private var whenText: String? {
        guard let start = draft.item.startAt, draft.item.timePrecision != .none else { return nil }
        let ask = FriendAsk(id: draft.id, person: "", name: "", title: draft.item.title,
                            startsAt: FriendAsk.wireDate(start),
                            precision: draft.item.timePrecision == .exact ? "exact" : "day", state: .asked)
        return ask.whenText()
    }

    private func header(friend: Friends.Friend?, sent: FriendAsk?) -> String {
        if sent == nil && (friend == nil || picking) { return "For \(draft.friendName.capitalized)? 📨" }
        let name = friend?.displayName ?? draft.friendName.capitalized
        return sent == nil ? "Send to \(name)? 📨" : "For \(name)"
    }

    private func sentText(_ ask: FriendAsk, friend: Friends.Friend) -> String {
        switch ask.state {
        case .asked: return "Sent. \(friend.displayName) will get an ask"
        case .added: return "Sent. It's on \(friend.displayName)'s list"
        default: return ask.stateText
        }
    }

    private func send(to friend: Friends.Friend) {
        busy = true
        problem = nil
        Task {
            do {
                try await friends.sendAsk(draft, to: friend)
                Haptics.success()
            } catch {
                problem = error.localizedDescription
            }
            busy = false
        }
    }

    private func pillButton(_ title: String, prominent: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
                .background(prominent ? Theme.primary : Theme.primarySoft, in: Capsule())
                .foregroundStyle(prominent ? Theme.onPrimary : Theme.onPrimarySoft)
        }
        .buttonStyle(.borderless)
        .disabled(busy)
    }
}

/// On Home: "Cat asked you 👋 Pick up the cake · Saturday", with Add it / No thanks.
struct FriendAsksSection: View {
    @State private var friends = Friends.shared
    @State private var busy: String?
    @State private var problem: String?

    var body: some View {
        let waiting = friends.asksToMe.filter { $0.state == .asked }
        if !waiting.isEmpty {
            Section {
                ForEach(waiting) { ask in
                    row(ask)
                }
            } header: {
                SectionTitle(waiting.count == 1 ? "A friend asked" : "Friends asked")
            }
            .alert("Hmm", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(problem ?? "")
            }
        }
    }

    private func row(_ ask: FriendAsk) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Avatar(name: ask.name, id: ask.person)
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(ask.name) asked you 👋")
                        .font(.footnote)
                        .foregroundStyle(Theme.secondaryText)
                    Text(ask.title)
                        .font(.body.weight(.semibold))
                        .lineLimit(2)
                    if let when = ask.whenText() {
                        Text(when)
                            .font(.subheadline)
                            .foregroundStyle(Theme.secondaryText)
                    }
                }
            }
            HStack(spacing: 10) {
                answerButton(ask, add: true)
                answerButton(ask, add: false)
                BlockMenu(person: Friends.Friend(id: ask.person, name: ask.name))
            }
        }
        .padding(.vertical, 4)
        .listRowBackground(Theme.surface)
    }

    private func answerButton(_ ask: FriendAsk, add: Bool) -> some View {
        Button {
            busy = ask.id
            Task {
                do {
                    try await friends.answerAsk(ask, add: add)
                    if add { Haptics.success() } else { Haptics.tap() }
                } catch {
                    problem = error.localizedDescription
                }
                busy = nil
            }
        } label: {
            Text(add ? "Add it" : "No thanks")
                .font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
                .background(add ? Theme.primary : Theme.primarySoft, in: Capsule())
                .foregroundStyle(add ? Theme.onPrimary : Theme.onPrimarySoft)
        }
        .buttonStyle(.borderless)
        .disabled(busy == ask.id)
    }
}

/// On a friend's row in You: what they can do to my list, and what I asked them.
struct FriendAskSettings: View {
    let friend: Friends.Friend

    @State private var friends = Friends.shared
    @State private var problem: String?

    var body: some View {
        let asked = friends.asksFromMe.filter { $0.person == friend.id }
        VStack(alignment: .leading, spacing: 8) {
            Text("Can add to my list")
                .font(.footnote)
                .foregroundStyle(Theme.secondaryText)
            Picker("Can add to my list", selection: Binding(
                get: { friend.straightOn == true },
                set: { on in
                    Task {
                        do { try await friends.setStraightOn(on, for: friend) } catch { problem = error.localizedDescription }
                    }
                })
            ) {
                Text("👋 Ask first").tag(false)
                Text("💕 Straight on").tag(true)
            }
            .pickerStyle(.segmented)
            if let problem {
                Text(problem).font(.footnote).foregroundStyle(Theme.error)
            }
            if !asked.isEmpty {
                Text("You asked \(friend.displayName)")
                    .font(.footnote)
                    .foregroundStyle(Theme.secondaryText)
                    .padding(.top, 4)
                ForEach(asked) { ask in
                    HStack(spacing: 8) {
                        Image(systemName: ask.state == .done ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(ask.state == .done ? Theme.primary : Theme.secondaryText)
                        Text(ask.title)
                            .foregroundStyle(ask.isOpen ? Theme.text : Theme.secondaryText)
                            .lineLimit(1)
                        Spacer(minLength: 4)
                        Text(ask.state == .done ? "Done" : (ask.whenText() ?? ask.stateText))
                            .font(.footnote)
                            .foregroundStyle(Theme.secondaryText)
                    }
                    .font(.subheadline)
                }
            }
        }
    }
}
