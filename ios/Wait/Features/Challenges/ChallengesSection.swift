import SwiftUI

/// The Habits tab's challenges, in three places so they never sit in the way of habits:
/// invites waiting on me at the top (they need an answer), the ones I'm in right under my
/// habits, and "Challenge a friend" with badges at the bottom. People who don't use
/// challenges only ever see that last small card. Only shown when the server has
/// challenges on for me.
struct ChallengesSection: View {
    enum Part {
        /// Friends who challenged me and are waiting on an answer. Nothing when there are none.
        case invites
        /// Challenges I'm in now. Nothing when there are none.
        case running
        /// Challenge a friend, and badges and past challenges.
        case start
    }

    let part: Part
    @Binding var making: Bool
    @Binding var opened: OpenChallenge?
    @State private var challenges = Challenges.shared

    var body: some View {
        Group {
            if challenges.isShown {
                switch part {
                case .invites: invites
                case .running: running
                case .start: start
                }
            }
        }
        // Loads once, from the part that is always on the page.
        .task { if part == .start { await challenges.load() } }
    }

    @ViewBuilder private var invites: some View {
        if !challenges.invites.isEmpty {
            Section {
                ForEach(challenges.invites) { challenge in
                    Button { opened = OpenChallenge(id: challenge.id) } label: { ChallengeRow(challenge: challenge, me: challenges.myId) }
                        .listRowBackground(Theme.primarySoft)
                }
            } header: {
                SectionTitle(challenges.invites.count == 1 ? "🏆 A friend challenged you" : "🏆 Friends challenged you")
            }
        }
    }

    @ViewBuilder private var running: some View {
        if !challenges.running.isEmpty {
            Section {
                ForEach(challenges.running) { challenge in
                    Button { opened = OpenChallenge(id: challenge.id) } label: { ChallengeRow(challenge: challenge, me: challenges.myId) }
                        .listRowBackground(Theme.surface)
                }
            } header: {
                SectionTitle("🏆 Your challenges")
            }
        }
    }

    private var start: some View {
        Section {
            Button {
                making = true
            } label: {
                Label("Challenge a friend", systemImage: "trophy")
            }
            .listRowBackground(Theme.surface)
            NavigationLink {
                ChallengeHistoryView()
            } label: {
                Label("Badges and past challenges", systemImage: "medal")
            }
            .listRowBackground(Theme.surface)
        } header: {
            SectionTitle("Challenges")
        } footer: {
            if challenges.running.isEmpty && challenges.invites.isEmpty {
                Text("Gym with a friend for 6 weeks, loser buys coffee. Any habit works, and everyone picks their own goal.")
            }
        }
    }
}

/// One challenge: emoji, name, where it's at, and who's in.
struct ChallengeRow: View {
    let challenge: Challenge
    let me: String?

    var body: some View {
        HStack(spacing: 12) {
            Text(challenge.emoji.isEmpty ? "🏆" : challenge.emoji)
                .font(.system(size: 22))
                .frame(width: 40, height: 40)
                .background(Theme.primarySoft, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(challenge.title).font(.body.weight(.semibold)).foregroundStyle(Theme.text)
                Text(status).font(.footnote).foregroundStyle(isInvite ? Theme.primary : Theme.secondaryText)
            }
            Spacer(minLength: 4)
            FaceStack(people: challenge.people.map { (id: $0.id, name: $0.name) }, size: 22, limit: 3)
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }

    private var isInvite: Bool { challenge.status(of: me) == .invited }

    /// "Angel challenged you", "Week 2 of 6 · 2 of 3", "Starts Mon, Jan 4".
    private var status: String {
        if isInvite { return "\(challenge.hostName) challenged you · tap to answer" }
        guard let week = challenge.week, let mine = challenge.person(me) else { return challenge.whenText }
        let done = challenge.checkedDays(mine.id, week: week).count
        return "\(challenge.whenText) · \(done) of \(mine.goal)" + (done >= mine.goal ? " 🎉" : "")
    }
}

/// A challenge to open in a sheet.
struct OpenChallenge: Identifiable, Hashable {
    let id: String
}
