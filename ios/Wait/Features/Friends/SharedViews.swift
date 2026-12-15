import SwiftUI

/// In a plan's details: who it's shared with (or a button to share it), and nudges
/// for each friend going.
struct SharedEventBlock: View {
    let item: Item

    @Environment(ItemStore.self) private var store
    @State private var friends = Friends.shared
    @State private var picking = false
    @State private var confirmsLeave = false
    @State private var problem: String?

    private var share: Share? { store.share(for: item.id) }

    /// A dated plan or to-do of my own, not a repeating one or a work session.
    private var canShare: Bool {
        friends.isAvailable && Friends.canShare(item)
    }

    private var isUpcoming: Bool {
        guard let start = item.startAt else { return false }
        return (item.endAt ?? start) > Date() || Calendar.current.isDateInToday(start)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let share, share.isGoing, !share.others.isEmpty {
                peopleCard(share)
                if item.status == .open, isUpcoming {
                    ForEach(share.others.filter(\.isGoing)) { member in
                        NudgeCard(share: share, member: member)
                    }
                }
                Text(share.createdBy == "" || share.members.first(where: { $0.id == share.createdBy })?.me == true
                     ? "Both of you can change or cancel it. Changes show up for everyone on it."
                     : "Shared by \(share.members.first { $0.id == share.createdBy }?.displayName ?? "a friend"). Anyone on it can change or cancel it.")
                    .font(.footnote)
                    .foregroundStyle(Theme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
                if share.members.first(where: { $0.id == share.createdBy })?.me == false {
                    Button("I can't make it anymore") { confirmsLeave = true }
                        .font(.subheadline)
                        .foregroundStyle(Theme.secondaryText)
                }
            } else if canShare {
                Button {
                    picking = true
                } label: {
                    Label("Invite a friend", systemImage: "person.badge.plus")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.primary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(14)
                        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
        .sheet(isPresented: $picking) {
            FriendPicker(title: "Invite to \(item.title)", excluded: Set(share?.others.filter { !$0.hasDeclined }.map(\.id) ?? [])) { ids in
                try await friends.share(item, with: ids)
            }
        }
        .confirmationDialog("Leave \(item.title)?", isPresented: $confirmsLeave, titleVisibility: .visible) {
            Button("I can't make it", role: .destructive) {
                guard let share else { return }
                Task {
                    do { try await friends.answer(share, going: false) } catch { problem = error.localizedDescription }
                }
            }
        } message: {
            Text("It comes off your calendar and stays on theirs.")
        }
        .alert("Hmm", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(problem ?? "")
        }
    }

    private func peopleCard(_ share: Share) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Shared with")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.secondaryText)
            ForEach(share.others) { member in
                MemberRow(share: share, member: member)
            }
            Divider()
            Button {
                picking = true
            } label: {
                Label("Invite a friend", systemImage: "plus")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.primary)
            }
            .buttonStyle(.plain)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

/// "Angel · Going", or "Can't make it" with a way to ask again.
struct MemberRow: View {
    let share: Share
    let member: Share.Member

    @State private var friends = Friends.shared
    @State private var busy = false
    @State private var problem: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                Avatar(name: member.displayName, id: member.id)
                Text(member.displayName)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Theme.text)
                Spacer()
                Text(member.isGoing ? "Going" : member.isInvited ? "Invited" : "Can't make it")
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(member.isGoing ? Theme.success.opacity(0.15) : Theme.surfaceSecondary, in: Capsule())
                    .foregroundStyle(member.isGoing ? Theme.success : Theme.secondaryText)
            }
            if member.hasDeclined {
                Button {
                    busy = true
                    Task {
                        do {
                            try await friends.invite(share, friendId: member.id)
                            Haptics.success()
                        } catch {
                            problem = error.localizedDescription
                        }
                        busy = false
                    }
                } label: {
                    Label(busy ? "Inviting…" : "Re-invite · let's try again", systemImage: "arrow.clockwise")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(Theme.primarySoft, in: Capsule())
                        .foregroundStyle(Theme.onPrimarySoft)
                }
                .buttonStyle(.plain)
                .disabled(busy)
            }
        }
        .alert("Hmm", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(problem ?? "")
        }
    }
}

/// "Nudge Angel": scheduled ones to tap on and off, and a right-now one (3 per event).
struct NudgeCard: View {
    let share: Share
    let member: Share.Member

    @State private var friends = Friends.shared
    @State private var busy = false
    @State private var problem: String?

    var body: some View {
        let scheduled = Set(share.scheduledNudges(for: member.id))
        let left = share.nudgesLeft(for: member.id)
        VStack(alignment: .leading, spacing: 12) {
            Text("Nudge \(member.displayName)")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.secondaryText)
            VStack(alignment: .leading, spacing: 8) {
                Text("Remind them")
                    .font(.footnote)
                    .foregroundStyle(Theme.secondaryText)
                FlowLayout(spacing: 6) {
                    ForEach(ShareNudges.choices) { choice in
                        let on = scheduled.contains(choice.minutes)
                        Button {
                            toggle(choice.minutes, in: scheduled)
                        } label: {
                            Text(on ? "✓ \(choice.label)" : choice.label)
                                .font(.subheadline.weight(.semibold))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 7)
                                .background(on ? Theme.primary : Theme.primarySoft, in: Capsule())
                                .foregroundStyle(on ? Theme.onPrimary : Theme.onPrimarySoft)
                        }
                        .buttonStyle(.plain)
                        .disabled(busy)
                    }
                }
            }
            Divider()
            HStack(spacing: 12) {
                Button(action: nudgeNow) {
                    Label("Nudge now", systemImage: "hand.wave")
                        .font(.body.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 11)
                        .background(left > 0 ? Theme.primary : Theme.surfaceSecondary, in: Capsule())
                        .foregroundStyle(left > 0 ? Theme.onPrimary : Theme.secondaryText)
                }
                .buttonStyle(.plain)
                .disabled(busy || left == 0)
                Text(left == 0 ? "None left for this one" : "\(left) of \(Share.nudgesNow) left")
                    .font(.footnote)
                    .foregroundStyle(Theme.secondaryText)
                    .frame(width: 96, alignment: .leading)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .alert("Hmm", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(problem ?? "")
        }
    }

    private func toggle(_ minutes: Int, in current: Set<Int>) {
        var next = current
        if next.contains(minutes) { next.remove(minutes) } else { next.insert(minutes) }
        busy = true
        Haptics.tap()
        Task {
            do {
                try await friends.setNudges(share, friendId: member.id, minutesBefore: Array(next))
            } catch {
                problem = error.localizedDescription
            }
            busy = false
        }
    }

    private func nudgeNow() {
        busy = true
        Task {
            do {
                try await friends.nudge(share, friendId: member.id)
                Haptics.success()
            } catch {
                problem = error.localizedDescription
            }
            busy = false
        }
    }
}

/// On Home: friends' invites, each with Going / Can't make it.
struct InvitesSection: View {
    @Environment(ItemStore.self) private var store
    @State private var friends = Friends.shared
    @State private var busy: String?
    @State private var problem: String?

    var body: some View {
        if !store.invites.isEmpty {
            Section {
                ForEach(store.invites) { share in
                    inviteRow(share)
                }
            } header: {
                SectionTitle(store.invites.count == 1 ? "An invite" : "Invites")
            }
            .alert("Hmm", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(problem ?? "")
            }
        }
    }

    private func inviteRow(_ share: Share) -> some View {
        let from = share.inviter?.displayName ?? "A friend"
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Avatar(name: from, id: share.inviter?.id ?? share.id)
                VStack(alignment: .leading, spacing: 2) {
                    Text(share.event?.title ?? share.listName ?? "")
                        .font(.body.weight(.semibold))
                        .lineLimit(2)
                    Text(subtitle(share, from: from))
                        .font(.subheadline)
                        .foregroundStyle(Theme.secondaryText)
                        .lineLimit(2)
                }
            }
            HStack(spacing: 10) {
                answerButton(share, going: true, title: share.kind == .list ? "Join" : "Going", prominent: true)
                answerButton(share, going: false, title: share.kind == .list ? "No thanks" : "Can't make it", prominent: false)
                if let inviter = share.inviter {
                    BlockMenu(person: Friends.Friend(id: inviter.id, name: inviter.name))
                }
            }
        }
        .padding(.vertical, 4)
        .listRowBackground(Theme.surface)
    }

    private func subtitle(_ share: Share, from: String) -> String {
        if share.kind == .list { return "A shared list from \(from)" }
        let when = share.event?.whenText().map { " · \($0)" } ?? ""
        return "From \(from)\(when)"
    }

    private func answerButton(_ share: Share, going: Bool, title: String, prominent: Bool) -> some View {
        Button {
            busy = share.id
            Task {
                do {
                    try await friends.answer(share, going: going)
                    if going { Haptics.success() }
                } catch {
                    problem = error.localizedDescription
                }
                busy = nil
            }
        } label: {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
                .background(prominent ? Theme.primary : Theme.primarySoft, in: Capsule())
                .foregroundStyle(prominent ? Theme.onPrimary : Theme.onPrimarySoft)
        }
        .buttonStyle(.borderless)
        .disabled(busy == share.id)
    }
}

/// Under a plan the chat added "with Angel": when Angel is my friend, one tap invites
/// him, so it's the same plan on his phone instead of just his name on mine.
struct ChatFriendInvites: View {
    let item: Item

    @State private var friends = Friends.shared
    @State private var busy: String?
    @State private var invited: [Friends.Friend] = []
    @State private var problem: String?

    private var candidates: [Friends.Friend] {
        guard friends.isAvailable, Friends.canShare(item) else { return [] }
        let taken = Set((ItemStore.shared.share(for: item.id)?.members.map(\.id) ?? []) + invited.map(\.id))
        var seen = Set<String>()
        return (item.people ?? []).compactMap { friends.friend(named: $0) }
            .filter { !taken.contains($0.id) && seen.insert($0.id).inserted }
    }

    var body: some View {
        VStack(spacing: 6) {
            ForEach(candidates) { friend in
                HStack(spacing: 10) {
                    Avatar(name: friend.displayName, id: friend.id, size: 28)
                    Text("\(friend.displayName) is your friend")
                        .font(.subheadline)
                        .foregroundStyle(Theme.text)
                    Spacer(minLength: 4)
                    Button {
                        invite(friend)
                    } label: {
                        Text("Invite")
                            .font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 7)
                            .background(Theme.primary, in: Capsule())
                            .foregroundStyle(Theme.onPrimary)
                    }
                    .buttonStyle(.borderless)
                    .disabled(busy != nil)
                }
            }
            ForEach(invited) { friend in
                HStack(spacing: 10) {
                    Avatar(name: friend.displayName, id: friend.id, size: 28)
                    Text("Invited \(friend.displayName). It shows up on their phone.")
                        .font(.subheadline)
                        .foregroundStyle(Theme.secondaryText)
                    Spacer(minLength: 4)
                    Image(systemName: "checkmark")
                        .font(.footnote.weight(.bold))
                        .foregroundStyle(Theme.primary)
                }
            }
            if let problem {
                Text(problem)
                    .font(.footnote)
                    .foregroundStyle(Theme.error)
            }
        }
        .padding(.horizontal, 4)
    }

    private func invite(_ friend: Friends.Friend) {
        busy = friend.id
        problem = nil
        Task {
            do {
                try await friends.share(ItemStore.shared.items.first { $0.id == item.id } ?? item, with: [friend.id])
                invited.append(friend)
                Haptics.success()
            } catch {
                problem = error.localizedDescription
            }
            busy = nil
        }
    }
}

/// "Angel wants to be friends": Accept or Not now, right on Home.
struct FriendRequestsSection: View {
    @State private var friends = Friends.shared
    @State private var busy: String?
    @State private var problem: String?

    var body: some View {
        if !friends.requests.isEmpty {
            Section {
                ForEach(friends.requests) { request in
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(spacing: 12) {
                            Avatar(name: request.displayName, id: request.id)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(request.displayName)
                                    .font(.body.weight(.semibold))
                                Text("Wants to be friends")
                                    .font(.subheadline)
                                    .foregroundStyle(Theme.secondaryText)
                            }
                        }
                        HStack(spacing: 10) {
                            button("Accept", prominent: true, request) { try await friends.accept(request) }
                            button("Not now", prominent: false, request) { try await friends.decline(request) }
                            BlockMenu(person: request)
                        }
                    }
                    .padding(.vertical, 4)
                    .listRowBackground(Theme.surface)
                }
            } header: {
                SectionTitle(friends.requests.count == 1 ? "A friend request" : "Friend requests")
            }
            .alert("Hmm", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(problem ?? "")
            }
        }
    }

    private func button(_ title: String, prominent: Bool, _ request: Friends.Friend,
                        work: @escaping () async throws -> Void) -> some View {
        Button {
            busy = request.id
            Task {
                do {
                    try await work()
                    if prominent { Haptics.success() }
                } catch {
                    problem = error.localizedDescription
                }
                busy = nil
            }
        } label: {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
                .background(prominent ? Theme.primary : Theme.primarySoft, in: Capsule())
                .foregroundStyle(prominent ? Theme.onPrimary : Theme.onPrimarySoft)
        }
        .buttonStyle(.borderless)
        .disabled(busy == request.id)
    }
}

/// A list's sharing: who's on it, invite more, or leave it. From the list's toolbar.
struct ListShareSheet: View {
    let list: ItemList

    @Environment(ItemStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var friends = Friends.shared
    @State private var picking = false
    @State private var confirmsLeave = false
    @State private var problem: String?

    private var share: Share? { store.share(for: list.id) }
    private var isMine: Bool {
        guard let share else { return true }
        return share.createdBy == "" || share.members.first { $0.id == share.createdBy }?.me == true
    }

    var body: some View {
        NavigationStack {
            List {
                if let share, !share.others.isEmpty {
                    Section {
                        ForEach(share.others) { member in
                            MemberRow(share: share, member: member)
                        }
                    } header: {
                        Text("Shared with")
                    } footer: {
                        Text("Everyone on it can add, check off and change things. Your stores stay yours.")
                    }
                } else {
                    Section {
                        Text("Share \(list.name) with a friend: you both see it, add to it and check things off.")
                            .foregroundStyle(Theme.secondaryText)
                    }
                }
                Section {
                    Button {
                        picking = true
                    } label: {
                        Label("Invite a friend", systemImage: "person.badge.plus")
                    }
                    if share != nil, !isMine {
                        Button("Leave this list", role: .destructive) { confirmsLeave = true }
                    }
                }
            }
            .navigationTitle(list.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .sheet(isPresented: $picking) {
                FriendPicker(title: "Share \(list.name)", excluded: Set(share?.others.filter { !$0.hasDeclined }.map(\.id) ?? [])) { ids in
                    try await friends.share(list, with: ids)
                }
            }
            .confirmationDialog("Leave \(list.name)?", isPresented: $confirmsLeave, titleVisibility: .visible) {
                Button("Leave", role: .destructive) {
                    guard let share else { return }
                    Task {
                        do {
                            try await friends.answer(share, going: false)
                            dismiss()
                        } catch {
                            problem = error.localizedDescription
                        }
                    }
                }
            } message: {
                Text("It comes off your phone and stays on theirs.")
            }
            .alert("Hmm", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(problem ?? "")
            }
        }
        .tint(Theme.primary)
    }
}
