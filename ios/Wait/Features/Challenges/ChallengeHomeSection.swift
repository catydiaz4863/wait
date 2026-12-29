import SwiftUI

/// Home's challenges, right under the top card: one small row each. Tap ✓ to log today
/// (the linked habit too); then 📸 opens the camera right away. Tap the row (or ✅) for the
/// board. Nothing here undoes a day, so a stray tap can't take a photo away.
/// Shown only while one is running and I'm in it.
struct ChallengeHomeSection: View {
    let now: Date
    @Environment(ItemStore.self) private var store
    @State private var challenges = Challenges.shared
    @State private var opened: OpenChallenge?
    @State private var busy: String?
    @State private var problem: String?

    var body: some View {
        let shown = challenges.isShown ? Array(challenges.running.filter { $0.hasStarted && $0.covers($0.today) }.prefix(3)) : []
        if !shown.isEmpty {
            Section {
                ForEach(shown) { challenge in
                    row(challenge)
                        .listRowBackground(Theme.surface)
                }
                if let problem {
                    Text(problem).font(.footnote).foregroundStyle(Theme.error).listRowBackground(Theme.surface)
                }
            }
            .sheet(item: $opened) { opened in
                ChallengeView(id: opened.id).environment(store)
            }
        }
    }

    private func row(_ challenge: Challenge) -> some View {
        let me = challenges.myId ?? ""
        let check = challenge.check(me, day: challenge.today)
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Button { opened = OpenChallenge(id: challenge.id) } label: {
                    HStack(spacing: 10) {
                        Text(challenge.emoji.isEmpty ? "🏆" : challenge.emoji).font(.title2)
                        VStack(alignment: .leading, spacing: 1) {
                            Text("🏆 \(ChallengeText.withWhom(challenge, me: me))")
                                .font(.subheadline.weight(.semibold)).lineLimit(1)
                            Text(ChallengeText.homeLine(challenge, me: me))
                                .font(.caption).foregroundStyle(Theme.secondaryText).lineLimit(1)
                        }
                        Spacer(minLength: 4)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint("Opens the challenge")
                if busy == challenge.id {
                    ProgressView()
                } else if check == nil {
                    Button { Task { await log(challenge, done: true) } } label: {
                        Text("✓ Log").font(.subheadline.weight(.heavy))
                            .padding(.horizontal, 14).frame(height: 36)
                            .foregroundStyle(Theme.onPrimary)
                            .background(Theme.primary, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Log \(challenge.title) today")
                } else {
                    // Done: a tap opens the challenge, never undoes (undo lives on the page).
                    Button { opened = OpenChallenge(id: challenge.id) } label: {
                        Text("✅").font(.title3)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(challenge.title) done today")
                    .accessibilityHint("Opens the challenge")
                }
            }
            // Logged, no photo yet: the camera is one tap away.
            if let check, check.photoId == nil, challenge.photos, busy != challenge.id {
                ProofButtons(challenge: challenge, day: challenge.today)
            }
        }
        .padding(.vertical, 2)
    }

    /// Logs (or undoes) today on the linked habit and the challenge together.
    private func log(_ challenge: Challenge, done: Bool) async {
        busy = challenge.id
        problem = nil
        defer { busy = nil }
        if let me = challenges.myId, let habitId = challenge.person(me)?.habit,
           let habit = store.habits.first(where: { $0.id == habitId }),
           let date = ChallengeDays.localDate(challenge.today, calendar: .current) {
            store.setCheck(habit, on: date, checked: done)
        }
        do {
            try await challenges.log(challenge, day: challenge.today, done: done)
            if done { Haptics.success() } else { Haptics.light() }
        } catch {
            problem = error.localizedDescription
        }
    }
}
