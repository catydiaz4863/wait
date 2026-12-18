import SwiftUI

/// The chat's answer about friends (40.5): when someone works, when they're free, or
/// times everyone is free. Worked out here from what each friend shares with me; a
/// friend who doesn't share gets "👀 Ask". Tapping a time opens the New form with them
/// invited, like the Calendar's "See with…".
struct FriendTimesView: View {
    let free: FreeTimes

    @Environment(ItemStore.self) private var store
    @State private var friends = Friends.shared
    @State private var loaded = false
    @State private var asked: Set<String> = []
    @State private var adding: AddStart?

    private let calendar = Calendar.current
    private var now: Date { Date() }

    private var who: FriendTimes.Who {
        FriendTimes.resolve(free.with, friends: friends.friends, circles: store.circles)
    }

    private var days: [Date] { FriendTimes.days(from: free.from, to: free.to, now: now, calendar: calendar) }

    var body: some View {
        let who = self.who
        VStack(alignment: .leading, spacing: 10) {
            if !loaded {
                ProgressView().controlSize(.small)
            } else if free.look == "work" {
                ForEach(who.shown) { friend in workCard(friend) }
            } else if free.look == "free" {
                ForEach(who.shown) { friend in freeCard(friend) }
            } else if !who.shown.isEmpty {
                together(who)
            }
            if loaded {
                ForEach(who.unknown, id: \.self) { name in
                    Text("I couldn’t find a friend called \(name).")
                        .font(.footnote)
                        .foregroundStyle(Theme.secondaryText)
                }
                if !who.notSharing.isEmpty {
                    let names = who.notSharing.map(\.displayName)
                    Text(who.shown.isEmpty && who.notSharing.count == 1
                         ? "\(names[0]) doesn’t share with you yet."
                         : FriendTimes.notSharingNote(names) ?? "")
                        .font(.footnote)
                        .foregroundStyle(Theme.secondaryText)
                    ForEach(who.notSharing) { friend in
                        askButton(friend, level: free.look == "work" ? .work : .busy)
                    }
                }
            }
        }
        .task(id: free.with) {
            for friend in who.shown { await friends.loadFree(of: friend) }
            loaded = true
        }
        .sheet(item: $adding) { start in
            AddView(start: start)
                .environment(store)
        }
    }

    // MARK: Pieces

    /// "💼 Angel works" with a line a day, or a nudge to ask for more.
    @ViewBuilder
    private func workCard(_ friend: Friends.Friend) -> some View {
        if friend.theirLevel < .work {
            Text("\(friend.displayName) shares only when they’re free or busy, not their work schedule.")
                .font(.footnote)
                .foregroundStyle(Theme.secondaryText)
            askButton(friend, level: .work)
        } else {
            let week = FriendTimes.work(friends.freeTimes[friend.id]?.blocks ?? [], days: days, calendar: calendar)
            VStack(alignment: .leading, spacing: 4) {
                Text("💼 \(friend.displayName) works").font(.subheadline.weight(.bold))
                if week.lines.isEmpty {
                    Text("Not on these days.").font(.footnote).foregroundStyle(Theme.secondaryText)
                }
                ForEach(week.lines, id: \.day) { line in
                    HStack(alignment: .firstTextBaseline) {
                        Text(FriendTimes.dayName(line.day, now: now, calendar: calendar))
                            .font(.footnote.weight(.semibold))
                            .frame(width: 70, alignment: .leading)
                        Text(line.text).font(.footnote)
                    }
                }
                if !week.lines.isEmpty, !week.off.isEmpty {
                    Text("Off " + week.off.map { FriendTimes.dayName($0, now: now, calendar: calendar) }.joined(separator: ", "))
                        .font(.footnote)
                        .foregroundStyle(Theme.secondaryText)
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
    }

    /// When one friend is free those days (from their busy times only).
    private func freeCard(_ friend: Friends.Friend) -> some View {
        let open = FriendTimes.together(busy: friends.freeTimes[friend.id]?.blocks ?? [], days: days, part: free.part,
                                        minutes: 60, now: now, calendar: calendar, count: 4)
        return VStack(alignment: .leading, spacing: 8) {
            Text(open.isEmpty ? "\(friend.displayName) looks busy then." : "\(friend.displayName) is free:")
                .font(.subheadline.weight(.semibold))
            ForEach(open) { stretch in
                timeButton(stretch, invite: [friend], circle: false)
            }
        }
    }

    /// Times everyone (me too) is free.
    private func together(_ who: FriendTimes.Who) -> some View {
        let busy = FreeTimeShare.busy(items: store.items, schedules: store.typedSchedules, phone: store.phoneBusy,
                                      now: now, calendar: calendar)
            + who.shown.flatMap { friends.freeTimes[$0.id]?.blocks ?? [] }
        let open = FriendTimes.together(busy: busy, days: days, part: free.part, minutes: free.minutes,
                                        now: now, calendar: calendar)
        let names = who.shown.map(\.displayName)
        let lead = who.circle || names.count > 1
            ? "Everyone who shares is free:"
            : "You and \(names.first ?? "they") are both free:"
        return VStack(alignment: .leading, spacing: 8) {
            Text(open.isEmpty ? "I couldn’t find a time you’re all free then. Try other days?" : lead)
                .font(.subheadline.weight(.semibold))
            ForEach(open) { stretch in
                timeButton(stretch, invite: who.shown, circle: who.circle)
            }
        }
    }

    private func timeButton(_ stretch: FreeTime.Block, invite: [Friends.Friend], circle: Bool) -> some View {
        Button {
            Haptics.tap()
            adding = AddStart(time: stretch.start, minutes: min(max(free.minutes, 30), stretch.minutes),
                              invite: invite.map(\.id), fromCircle: circle,
                              note: SeeWith.formNote(friends: invite.count))
        } label: {
            HStack {
                Text("🗓 " + FriendTimes.dayName(stretch.start, now: now, calendar: calendar) + " "
                     + FriendTimes.span(stretch.start, stretch.end, calendar: calendar))
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Image(systemName: "plus")
                    .font(.footnote.weight(.bold))
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(Theme.primarySoft, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .foregroundStyle(Theme.onPrimarySoft)
        }
        .buttonStyle(.plain)
        .accessibilityHint("Makes a plan then, with them invited")
    }

    private func askButton(_ friend: Friends.Friend, level: FreeTime.Level) -> some View {
        let done = asked.contains(friend.id)
        return Button {
            asked.insert(friend.id)
            Haptics.success()
            Task { try? await friends.askToSee(level, of: friend) }
        } label: {
            Text(done ? "Asked \(friend.displayName)" : "👀 Ask \(friend.displayName)")
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 14)
                .frame(height: 36)
                .background(done ? Theme.surface : Theme.primary, in: Capsule())
                .foregroundStyle(done ? Theme.secondaryText : Theme.onPrimary)
        }
        .buttonStyle(.plain)
        .disabled(done)
    }
}
