import SwiftUI

// Seeing time with friends (mock section 40): the question when we become friends
// (40.6), and answering "👀 Angel wants to see your work schedule" (40.9).

/// One choice in a list of round radio cards (40.6, 40.9).
struct LevelChoiceCard: View {
    let title: String
    let detail: String
    let isOn: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Circle()
                    .strokeBorder(isOn ? Theme.primary : Theme.border, lineWidth: isOn ? 6 : 2)
                    .frame(width: 22, height: 22)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.body.weight(.bold)).foregroundStyle(Theme.text)
                    Text(detail).font(.footnote).foregroundStyle(Theme.secondaryText)
                }
                Spacer(minLength: 0)
            }
            .padding(12)
            .background(isOn ? Theme.primarySoft : Theme.surfaceSecondary, in: RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(isOn ? Theme.primary : .clear, lineWidth: 2))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? [.isSelected] : [])
    }
}

/// 40.6: "You and Angel are friends · What can Angel see on your calendar?" Free and busy
/// is already picked; one tap on Done.
struct FreeLevelQuestion: View {
    let friendId: String

    @Environment(\.dismiss) private var dismiss
    @State private var friends = Friends.shared
    @State private var level: FreeTime.Level = .busy
    @State private var problem: String?
    @State private var saving = false

    private var name: String { friends.friend(friendId)?.displayName ?? "Your friend" }

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                Text("🎉").font(.system(size: 44))
                Text("You and \(name) are friends")
                    .font(.title3.weight(.heavy))
                    .multilineTextAlignment(.center)
                Text("What can \(name) see on your calendar?")
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondaryText)
                    .multilineTextAlignment(.center)
                ForEach([FreeTime.Level.busy, .work, .all, .none]) { choice in
                    LevelChoiceCard(title: choice.title,
                                    detail: choice == .none ? "\(name) can ask you later." : choice.detail,
                                    isOn: level == choice) { level = choice }
                }
                Button(action: done) {
                    Text(saving ? "Saving…" : "Done")
                        .font(.headline)
                        .frame(maxWidth: .infinity, minHeight: 50)
                        .background(Theme.primary, in: Capsule())
                        .foregroundStyle(Theme.onPrimary)
                }
                .buttonStyle(.plain)
                .disabled(saving)
                if let problem {
                    Text(problem).font(.footnote).foregroundStyle(Theme.error)
                }
                Text("Never to-dos, lists or habits. Change it anytime on \(name)'s page.")
                    .font(.footnote)
                    .foregroundStyle(Theme.secondaryText)
                    .multilineTextAlignment(.center)
            }
            .padding(20)
        }
        .background(Theme.surface)
        .presentationDetents([.large])
        .onAppear {
            // Turned it all off: nothing is shared, so nothing is picked for them either.
            if friends.freeOff { level = .none } else if let friend = friends.friend(friendId) { level = friend.myChosenLevel }
        }
    }

    private func done() {
        guard let friend = friends.friend(friendId), friend.myChosenLevel != level else {
            dismiss()
            return
        }
        saving = true
        Task {
            do {
                try await friends.setLevel(level, with: friend)
                Haptics.success()
                dismiss()
            } catch {
                problem = error.localizedDescription
            }
            saving = false
        }
    }
}

/// 40.9: what they'd get, For 1 hour or Always, then Share. Not now and Decline below.
struct FreeAskSheet: View {
    let friendId: String

    @Environment(\.dismiss) private var dismiss
    @State private var friends = Friends.shared
    @State private var always = false
    @State private var problem: String?
    @State private var busy = false

    private var ask: Friends.FreeAsk? { friends.freeAsks.first { $0.id == friendId } }
    private var friend: Friends.Friend? { friends.friend(friendId) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let ask, let friend {
                HStack(spacing: 12) {
                    Avatar(name: friend.displayName, id: friend.id, size: 44)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(friend.displayName) \(ask.level.asking)")
                            .font(.title3.weight(.heavy))
                        Text("Now they see \(friend.myLevel.short.lowercased())")
                            .font(.subheadline)
                            .foregroundStyle(Theme.secondaryText)
                    }
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text("THEY’D SEE")
                        .font(.caption.weight(.heavy))
                        .foregroundStyle(Theme.secondaryText)
                    Text(Self.example(ask.level, busy: FreeTimeShare.shared.myBusy()))
                        .font(.subheadline)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
                .background(Theme.surfaceSecondary, in: RoundedRectangle(cornerRadius: 16))
                LevelChoiceCard(title: "For 1 hour", detail: "Then it goes back by itself", isOn: !always) { always = false }
                LevelChoiceCard(title: "Always", detail: "Until you change it", isOn: always) { always = true }
                Button { answer(always ? .always : .hour) } label: {
                    Text("Share")
                        .font(.headline)
                        .frame(maxWidth: .infinity, minHeight: 50)
                        .background(Theme.primary, in: Capsule())
                        .foregroundStyle(Theme.onPrimary)
                }
                .buttonStyle(.plain)
                .disabled(busy)
                HStack(spacing: 8) {
                    secondary("Not now") { answer(.notnow) }
                    secondary("Decline") { answer(.decline) }
                }
                if let problem {
                    Text(problem).font(.footnote).foregroundStyle(Theme.error)
                }
                Text("Not now: they can ask again tomorrow. Decline: not for 30 days. \(friend.displayName) isn't told which.")
                    .font(.footnote)
                    .foregroundStyle(Theme.secondaryText)
                    .frame(maxWidth: .infinity)
                    .multilineTextAlignment(.center)
            } else {
                Text("Already answered.")
                    .foregroundStyle(Theme.secondaryText)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 30)
            }
        }
        .padding(20)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Theme.surface)
        .presentationDetents([.medium, .large])
        .task { if ask == nil { await friends.load() } }
    }

    private func secondary(_ title: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity, minHeight: 40)
                .background(Theme.surfaceSecondary, in: Capsule())
                .foregroundStyle(Theme.text)
        }
        .buttonStyle(.plain)
        .disabled(busy)
    }

    private func answer(_ answer: Friends.FreeAnswer) {
        guard let ask else { return }
        busy = true
        Task {
            do {
                try await friends.answer(ask, answer)
                Haptics.light()
                dismiss()
            } catch {
                problem = error.localizedDescription
            }
            busy = false
        }
    }

    /// "💼 Work · 9 AM – 3 PM, instead of just “Busy”", from my own coming week.
    static func example(_ level: FreeTime.Level, busy: [FreeTime.Block], calendar: Calendar = .current) -> String {
        switch level {
        case .work:
            if let shift = busy.first(where: { $0.kind == .work || $0.kind == .school }) {
                return "\(shift.label) · \(FreeTime.range(shift, calendar: calendar)), instead of just “Busy”"
            }
            return "“Work” or “School” on your shifts, instead of just “Busy”"
        case .all:
            if let plan = busy.first(where: { $0.kind == .plan && $0.title != nil }), let title = plan.title {
                return "“\(title)” · \(FreeTime.range(plan, calendar: calendar)), instead of just “Busy”. Only plans you made in wait."
            }
            return "Names of plans you made in wait., instead of just “Busy”"
        case .busy, .none:
            return "When you're busy, without names"
        }
    }
}
