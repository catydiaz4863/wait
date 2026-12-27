import SwiftUI

/// Badges, earned once and never lost, worked out on the phone from the challenges I was
/// in (docs/CHALLENGES.md, Badges). "On a Roll" is the one that only shows while it's true.
enum ChallengeBadges {
    enum Badge: String, CaseIterable, Identifiable {
        case gymRat, bookworm, challenger, neverMissed, comeback, rideOrDie, goodSport, teamPlayer, onARoll
        var id: String { rawValue }

        var emoji: String {
            switch self {
            case .gymRat: "🐀"
            case .bookworm: "🐛"
            case .challenger: "🏆"
            case .neverMissed: "🎯"
            case .comeback: "🔄"
            case .rideOrDie: "🤞"
            case .goodSport: "🤝"
            case .teamPlayer: "🙌"
            case .onARoll: "🔥"
            }
        }

        var title: String {
            switch self {
            case .gymRat: "Gym Rat"
            case .bookworm: "Bookworm"
            case .challenger: "Challenger"
            case .neverMissed: "Never Missed"
            case .comeback: "Comeback"
            case .rideOrDie: "Ride or Die"
            case .goodSport: "Good Sport"
            case .teamPlayer: "Team Player"
            case .onARoll: "On a Roll"
            }
        }

        var how: String {
            switch self {
            case .gymRat: "Finish 3 gym challenges"
            case .bookworm: "Finish 3 reading challenges"
            case .challenger: "Start 5 challenges"
            case .neverMissed: "Hit your goal every week of one"
            case .comeback: "Win after being behind at the halfway point"
            case .rideOrDie: "Do 5 with the same friend"
            case .goodSport: "Settle every stake you owed"
            case .teamPlayer: "Win 3 team challenges"
            case .onARoll: "Win your last 3"
            }
        }
    }

    static func isGym(_ c: Challenge) -> Bool {
        let title = c.title.lowercased()
        return ["gym", "workout", "lift", "run", "exercise"].contains { title.contains($0) } || ["🏋️", "💪", "🏃"].contains(c.emoji)
    }

    static func isReading(_ c: Challenge) -> Bool {
        let title = c.title.lowercased()
        return ["read", "book"].contains { title.contains($0) } || ["📖", "📚"].contains(c.emoji)
    }

    /// Did I win the whole thing (team: did we).
    static func won(_ c: Challenge, me: String) -> Bool {
        guard let final = c.finalResult else { return false }
        return c.mode == .team ? final.team : final.winners.contains(me) && !final.losers.isEmpty
    }

    static func earned(_ all: [Challenge], me: String) -> [Badge] {
        let done = all.filter { $0.state == .done && $0.status(of: me) == .in }.sorted { $0.startsOn < $1.startsOn }
        var badges: [Badge] = []
        if done.filter(isGym).count >= 3 { badges.append(.gymRat) }
        if done.filter(isReading).count >= 3 { badges.append(.bookworm) }
        if all.filter({ $0.host == me && $0.state != .cancelled }).count >= 5 { badges.append(.challenger) }
        let neverMissed = done.contains { c in
            guard let mine = c.person(me) else { return false }
            return (0..<c.weeks).allSatisfy { week in mine.pausedWeek == week || c.checkedDays(me, week: week).count >= mine.goal }
        }
        if neverMissed { badges.append(.neverMissed) }
        let comeback = done.contains { c in
            guard c.mode == .goal || c.mode == .most, won(c, me: me), c.weeks >= 2 else { return false }
            let half = c.weeks / 2
            let wins = { (id: String) in c.results.filter { !$0.final && $0.week < half && $0.winners.contains(id) }.count }
            let mine = wins(me)
            return c.joined.contains { $0.id != me && wins($0.id) > mine }
        }
        if comeback { badges.append(.comeback) }
        var together: [String: Int] = [:]
        for c in done { for person in c.joined where person.id != me { together[person.id, default: 0] += 1 } }
        if together.values.contains(where: { $0 >= 5 }) { badges.append(.rideOrDie) }
        let owed = done.flatMap { c in c.results.filter { result in result.losers.contains(me) && !result.final } }
        if !owed.isEmpty, owed.allSatisfy({ $0.settled.contains(me) }) { badges.append(.goodSport) }
        if done.filter({ $0.mode == .team && won($0, me: me) }).count >= 3 { badges.append(.teamPlayer) }
        let lastThree = done.filter { $0.mode != .owe }.suffix(3)
        if lastThree.count == 3, lastThree.allSatisfy({ won($0, me: me) }) { badges.append(.onARoll) }
        return badges
    }

    // MARK: - Shown to friends

    static let shownKey = "challengeBadgesShown"
    private static let sentKey = "challengeBadgesSent"

    /// The 2 friends see: the rarest ones first.
    static func shown(_ earned: [Badge]) -> [Badge] {
        let order: [Badge] = [.onARoll, .comeback, .neverMissed, .rideOrDie, .teamPlayer, .gymRat, .bookworm, .goodSport, .challenger]
        return Array(order.filter(earned.contains).prefix(2))
    }

    /// Friends see my top 2 only while "Show my badges to friends" is on; off clears them.
    /// Only sends when that changed.
    @MainActor
    static func share(force: Bool = false) async {
        let challenges = Challenges.shared
        guard Friends.shared.isAvailable, challenges.isShown, let me = challenges.myId else { return }
        let on = UserDefaults.standard.bool(forKey: shownKey)
        let ids = on ? shown(earned(challenges.challenges, me: me)).map(\.rawValue) : []
        let joined = ids.joined(separator: ",")
        guard force || UserDefaults.standard.string(forKey: sentKey) != joined else { return }
        if (try? await Friends.shared.setBadges(ids)) != nil {
            UserDefaults.standard.set(joined, forKey: sentKey)
        }
    }

    struct Totals: Equatable {
        var finished = 0
        var checkIns = 0
        var weeksWon = 0
        var won = 0
    }

    /// Totals that never go down.
    static func totals(_ all: [Challenge], me: String) -> Totals {
        let mine = all.filter { $0.status(of: me) == .in }
        return Totals(
            finished: mine.filter { $0.state == .done }.count,
            checkIns: mine.reduce(0) { sum, c in sum + c.checks.filter { $0.who == me }.count },
            weeksWon: mine.reduce(0) { sum, c in sum + c.wins(me) },
            won: mine.filter { $0.state == .done && won($0, me: me) }.count)
    }
}

/// The Challenges page (from Habits): totals that never reset, the trophy shelf, and past
/// challenges (mockup: History, Badge).
struct ChallengeHistoryView: View {
    @Environment(ItemStore.self) private var store
    @State private var challenges = Challenges.shared
    @State private var opened: OpenChallenge?
    @AppStorage(ChallengeBadges.shownKey) private var showsBadges = false

    var body: some View {
        let me = challenges.myId ?? ""
        let totals = ChallengeBadges.totals(challenges.challenges, me: me)
        let earned = Set(ChallengeBadges.earned(challenges.challenges, me: me))
        List {
            Section {
                HStack(spacing: 10) {
                    tile("\(totals.finished)", "finished")
                    tile("\(totals.checkIns)", "check-ins")
                    tile("\(totals.weeksWon)", "weeks won")
                }
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
            } header: {
                SectionTitle("So far")
            }

            Section {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: 10)], spacing: 10) {
                    ForEach(ChallengeBadges.Badge.allCases.filter { $0 != .onARoll || earned.contains($0) }) { badge in
                        let on = earned.contains(badge)
                        VStack(spacing: 4) {
                            Text(badge.emoji).font(.system(size: 30)).opacity(on ? 1 : 0.35)
                            Text(badge.title).font(.caption.weight(.bold)).foregroundStyle(on ? Theme.text : Theme.secondaryText)
                            Text(badge.how).font(.caption2).foregroundStyle(Theme.secondaryText)
                                .multilineTextAlignment(.center).lineLimit(3)
                        }
                        .frame(maxWidth: .infinity, minHeight: 110)
                        .padding(8)
                        .background(on ? Theme.primarySoft : Theme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.outline))
                        .accessibilityElement(children: .combine)
                        .accessibilityValue(on ? "Earned" : "Not yet")
                    }
                }
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
            } header: {
                SectionTitle("Trophy shelf")
            } footer: {
                Text("Earned once, never lost.")
            }

            Section {
                Toggle(isOn: Binding(get: { showsBadges }, set: { on in
                    showsBadges = on
                    Task { await ChallengeBadges.share(force: true) }
                })) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Show my badges to friends").font(.body.weight(.semibold))
                        Text(showsBadges && !earned.isEmpty
                             ? "Friends see " + ChallengeBadges.shown(Array(earned)).map { "\($0.emoji) \($0.title)" }.joined(separator: " · ") + " next to your name."
                             : "Your top 2, next to your name. Off unless you turn it on.")
                            .font(.footnote).foregroundStyle(Theme.secondaryText)
                    }
                }
                .listRowBackground(Theme.surface)
            }

            if !challenges.ended.isEmpty {
                Section {
                    ForEach(challenges.ended) { challenge in
                        Button { opened = OpenChallenge(id: challenge.id) } label: {
                            HStack(spacing: 12) {
                                Text(challenge.emoji.isEmpty ? "🏆" : challenge.emoji).font(.title2)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(challenge.title).font(.body.weight(.semibold)).foregroundStyle(Theme.text)
                                    Text(pastLine(challenge, me: me)).font(.footnote).foregroundStyle(Theme.secondaryText)
                                }
                                Spacer()
                                if ChallengeBadges.won(challenge, me: me) { Text("🏆") }
                            }
                        }
                        .listRowBackground(Theme.surface)
                    }
                } header: {
                    SectionTitle("Past challenges")
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .navigationTitle("Challenges")
        .sheet(item: $opened) { opened in
            ChallengeView(id: opened.id).environment(store)
        }
    }

    /// "6 weeks with Angel · 14 check-ins".
    private func pastLine(_ c: Challenge, me: String) -> String {
        let others = c.joined.filter { $0.id != me }.map(\.name)
        let with = others.isEmpty ? "" : " with \(others.formatted(.list(type: .and)))"
        let mine = c.checks.filter { $0.who == me }.count
        return "\(c.weeks) \(c.weeks == 1 ? "week" : "weeks")\(with) · \(mine) check-ins"
    }

    private func tile(_ number: String, _ label: String) -> some View {
        VStack(spacing: 2) {
            Text(number).font(.title2.weight(.bold)).foregroundStyle(Theme.onPrimarySoft).minimumScaleFactor(0.6).lineLimit(1)
            Text(label).font(.caption).foregroundStyle(Theme.onPrimarySoft)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .background(Theme.primarySoft, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.outline))
        .accessibilityElement(children: .combine)
    }
}
