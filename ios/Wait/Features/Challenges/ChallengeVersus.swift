import SwiftUI

// The top of a running challenge (mockup 3, How it's going): everyone's week as a ring,
// "VS" between two people, and the weeks so far as a bar. Never shames: no red, nothing
// goes down, a week nobody won is just a dot.

struct ChallengeVersusCard: View {
    let challenge: Challenge
    let me: String?

    static let cocoa = Color(hex: 0x443028)
    static let track = Color(hex: 0x5C463D)
    static let peach = Color(hex: 0xE9A880)
    static let sky = Color(hex: 0xA8C4CB)
    static let blush = Color(hex: 0xE8D9D2)

    var body: some View {
        let week = challenge.week ?? 0
        // Me first, then everyone else in the order the board shows.
        let standings = challenge.standings(week: week)
        let people = standings.filter { $0.id == me } + standings.filter { $0.id != me }
        if challenge.hasStarted, people.count >= 2 {
            VStack(spacing: 14) {
                if people.count == 2 {
                    HStack(alignment: .top) {
                        ring(people[0], color: Self.peach)
                        Spacer(minLength: 0)
                        Text("VS")
                            .font(.system(size: 20, weight: .heavy))
                            .foregroundStyle(Self.cocoa)
                            .frame(width: 50, height: 50)
                            .background(Self.peach, in: Circle())
                            .rotationEffect(.degrees(-8))
                            .padding(.top, 18)
                            .accessibilityHidden(true)
                        Spacer(minLength: 0)
                        ring(people[1], color: Self.sky)
                    }
                } else {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(alignment: .top, spacing: 8) {
                            ForEach(Array(people.enumerated()), id: \.element.id) { index, standing in
                                ring(standing, color: index == 0 ? Self.peach : Self.sky, size: 66)
                            }
                        }
                    }
                }
                if challenge.weeks > 1, challenge.weeks <= 12 {
                    weeksBar(now: week)
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity)
            .background {
                ZStack {
                    Self.cocoa
                    Circle().fill(Color(hex: 0xC46545)).opacity(0.25).frame(width: 160, height: 160).offset(x: -150, y: -70)
                    Circle().fill(Color(hex: 0x617980)).opacity(0.35).frame(width: 160, height: 160).offset(x: 150, y: 80)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
        }
    }

    private func ring(_ standing: Challenge.Standing, color: Color, size: CGFloat = 84) -> some View {
        let goal = max(standing.person.goal, 1)
        let part = min(Double(standing.done) / Double(goal), 1)
        let name = ChallengeText.who(standing.id, in: challenge, me: me)
        return VStack(spacing: 6) {
            ZStack {
                Circle().stroke(Self.track, lineWidth: 6)
                Circle().trim(from: 0, to: part)
                    .stroke(color, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Avatar(name: standing.person.name, id: standing.id, size: size - 22)
            }
            .frame(width: size, height: size)
            Text(name).font(.subheadline.weight(.heavy)).foregroundStyle(.white).lineLimit(1)
            Text(standing.paused ? "Paused this week" : "\(standing.done) of \(standing.person.goal) this week")
                .font(.caption).foregroundStyle(Self.blush).lineLimit(1)
        }
        .frame(width: 110)
        .accessibilityElement(children: .combine)
    }

    /// One block a week: who took it, NOW, and a 🏆 at the end.
    private func weeksBar(now: Int) -> some View {
        HStack(spacing: 5) {
            ForEach(0..<challenge.weeks, id: \.self) { week in
                let result = challenge.results.first { $0.week == week && !$0.final }
                Group {
                    if let result {
                        Text(Self.label(result, in: challenge, me: me))
                            .foregroundStyle(Self.cocoa)
                            .frame(maxWidth: .infinity, minHeight: 30)
                            .background(Self.peach, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                    } else if week == now, challenge.state == .on {
                        Text("NOW")
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity, minHeight: 30)
                            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .strokeBorder(Self.peach, style: StrokeStyle(lineWidth: 2, dash: [4, 3])))
                    } else {
                        Text(week == challenge.weeks - 1 ? "🏆" : " ")
                            .frame(maxWidth: .infinity, minHeight: 30)
                            .background(Self.track, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                    }
                }
                .font(.system(size: challenge.weeks > 8 ? 9 : 11, weight: .heavy))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Week \(now + 1) of \(challenge.weeks)")
    }

    /// "YOU", "ANGEL", "BOTH", "ALL", "🙌" (team made it), "·" (nobody this time).
    static func label(_ result: Challenge.Result, in challenge: Challenge, me: String?) -> String {
        if challenge.mode == .team { return result.team ? "🙌" : "·" }
        if result.winners.isEmpty { return "·" }
        if result.losers.isEmpty { return challenge.joined.count == 2 ? "BOTH" : "ALL" }
        if result.winners.count == 1, let one = result.winners.first {
            return one == me ? "YOU" : (challenge.person(one)?.name.split(separator: " ").first.map(String.init) ?? "WON").uppercased()
        }
        return "\(result.winners.count) WON"
    }
}

/// Tags for today's check-in, one tap each: "+ Leg day", "+ With Angel", "+ PR!".
struct ChallengeTagRow: View {
    let challenge: Challenge
    let check: Challenge.Check
    let me: String?
    @State private var problem: String?

    var body: some View {
        let options = Self.suggestions(for: challenge, me: me, tags: check.tags)
        VStack(alignment: .leading, spacing: 6) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(options, id: \.self) { tag in
                        let on = check.tags.contains(tag)
                        Button { Task { await toggle(tag) } } label: {
                            Text(on ? "✓ \(tag)" : "+ \(tag)")
                                .font(.footnote.weight(.bold))
                                .padding(.horizontal, 12).frame(height: 32)
                                .foregroundStyle(on ? Theme.onPrimary : Theme.text)
                                .background(on ? Theme.primary : Theme.surfaceSecondary, in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(on ? .isSelected : [])
                    }
                }
            }
            if let problem { Text(problem).font(.caption).foregroundStyle(Theme.error) }
        }
    }

    private func toggle(_ tag: String) async {
        problem = nil
        var tags = check.tags
        if let index = tags.firstIndex(of: tag) { tags.remove(at: index) } else { tags.append(tag) }
        do {
            try await Challenges.shared.log(challenge, day: check.day, done: true, tags: Array(tags.suffix(4)))
            Haptics.tap()
        } catch {
            problem = error.localizedDescription
        }
    }

    /// A few that fit the challenge, "With <friend>", and "PR!". Tags already on stay listed.
    static func suggestions(for challenge: Challenge, me: String?, tags: [String] = []) -> [String] {
        let title = challenge.title.lowercased()
        var list: [String]
        if ["gym", "lift", "workout", "work out", "train", "fitness"].contains(where: { title.contains($0) }) {
            list = ["Leg day", "Arms", "Cardio"]
        } else if ["run", "walk", "steps", "bike", "swim"].contains(where: { title.contains($0) }) {
            list = ["Long one", "Outside"]
        } else if ["read", "book"].contains(where: { title.contains($0) }) {
            list = ["Finished a chapter"]
        } else if ["study", "homework", "class", "learn"].contains(where: { title.contains($0) }) {
            list = ["Deep focus"]
        } else {
            list = []
        }
        let others = challenge.joined.filter { $0.id != me }
        if others.count == 1, let friend = others.first?.name.split(separator: " ").first {
            list.append("With \(friend)")
        } else if others.count > 1 {
            list.append("Together")
        }
        list += ["PR!", "Felt great"]
        for tag in tags where !list.contains(tag) { list.insert(tag, at: 0) }
        return list
    }
}
