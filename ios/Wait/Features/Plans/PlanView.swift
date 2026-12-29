import MapKit
import SwiftUI

/// One shared plan, for everyone on it: vote (34.12), the host's extras while it runs
/// (34.13), everyone and what they picked (34.14), no clear win (34.20), and once it's
/// decided, RSVP and who's going (34.16), then "You're going!" (34.21).
struct PlanView: View {
    let planId: String
    @Environment(\.dismiss) private var dismiss
    @State private var plans = SharedPlans.shared
    @State private var picks: [Int: Set<Int>] = [:]
    @State private var pickedFor: String?
    @State private var busy = false
    @State private var problem: String?
    @State private var showsEveryone = false
    @State private var showsGoing = false
    @State private var picking: SharedPlan.Question?
    @State private var changing: SharedPlan.Question?
    @State private var confirmsCancel = false
    @State private var confirmsLeave = false
    /// 58: Edit plan, and "Start over with a new vote".
    @State private var editing = false
    @State private var confirmsRestart = false

    var body: some View {
        NavigationStack {
            Group {
                if let plan = plans.plan(planId) {
                    content(plan)
                } else {
                    ContentUnavailableView("That plan isn’t there anymore", systemImage: "calendar.badge.exclamationmark")
                }
            }
            .background(Theme.background)
            .navigationTitle(plans.plan(planId)?.title ?? "")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }.fontWeight(.semibold)
                }
                if let plan = plans.plan(planId), plan.state != .cancelled {
                    ToolbarItem(placement: .primaryAction) { menu(plan) }
                }
            }
            .refreshable { await plans.load() }
        }
        .tint(Theme.primary)
        .task { await plans.load() }
        .sheet(isPresented: $showsEveryone) {
            if let plan = plans.plan(planId) { PlanPeopleSheet(plan: plan) }
        }
        .sheet(isPresented: $showsGoing) {
            if let plan = plans.plan(planId) { YoureGoingSheet(plan: plan) }
        }
        .sheet(isPresented: $editing) {
            if let plan = plans.plan(planId) { EditPlanSheet(plan: plan) }
        }
        .sheet(item: $changing) { question in
            if let plan = plans.plan(planId) { ChangeOptionsSheet(plan: plan, question: question) }
        }
        .alert("Hmm", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(problem ?? "")
        }
    }

    @ViewBuilder
    private func content(_ plan: SharedPlan) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                hero(plan)
                switch plan.state {
                case .voting: voting(plan)
                case .stuck: stuck(plan)
                case .decided: decided(plan)
                case .cancelled:
                    PlanCard(title: nil) {
                        Text("🚫 \(plan.isHost ? "You" : plan.host.name) cancelled this plan.")
                            .font(.body.weight(.semibold))
                    }
                }
            }
            .padding(16)
        }
        .onAppear { startPicks(plan) }
        .onChange(of: plan.round) { if let fresh = plans.plan(planId) { startPicks(fresh, force: true) } }
    }

    // MARK: - The banner

    private func hero(_ plan: SharedPlan) -> some View {
        PlanHero(title: plan.title, emoji: plan.emoji, subtitle: subtitle(plan)) {
            switch plan.state {
            case .voting:
                HStack(spacing: 6) {
                    if plan.isHost { HeroPill(text: "\(plan.voters.count) / ~\(plan.expected) voted") }
                    if let left = PlanText.left(plan.deadline) { HeroPill(text: "⏳ \(left)") }
                }
            case .decided:
                VStack(alignment: .leading, spacing: 2) {
                    Text(PlanText.when(plan)).font(.title3.weight(.heavy))
                    if let place = plan.final.place?.label { Text("📍 \(place)").font(.subheadline) }
                }
                .padding(.top, 4)
            default:
                EmptyView()
            }
        }
    }

    private func subtitle(_ plan: SharedPlan) -> String {
        let question = plan.openQuestions.first ?? plan.questions.first { $0.winner == nil }
        switch plan.state {
        case .voting:
            if plan.mode == .rounds, plan.rounds > 1, let question {
                return "Round \(plan.roundNumber) of \(plan.rounds) · \(question.kind.icon) \(question.text)"
            }
            return "\(plan.isHost ? "You’re" : "\(plan.host.name)’s") asking · tap all that work"
        case .stuck:
            return "Round \(plan.roundNumber) closed\(question.map { " · \($0.kind.icon) \($0.text)" } ?? "")"
        case .decided:
            return "🎉 Decided by vote"
        case .cancelled:
            return "Cancelled"
        }
    }

    // MARK: - 34.12 / 34.13 Voting

    @ViewBuilder
    private func voting(_ plan: SharedPlan) -> some View {
        let settled = plan.questions.filter { $0.winningOption != nil }
        if !settled.isEmpty {
            FlowLayout(spacing: 6) {
                ForEach(settled) { question in
                    PlanChip(text: "✅ \(question.winningOption?.label ?? "")", selected: false)
                }
            }
        }
        ForEach(plan.openQuestions) { question in
            PlanCard(title: "\(question.kind.icon) \(question.text)") {
                let top = question.options.indices.map(question.votes).max() ?? 0
                ForEach(Array(question.options.enumerated()), id: \.offset) { index, option in
                    VoteRow(label: option.label, faces: faces(option, in: plan), count: question.votes(index), top: top,
                            picked: picks[question.idx]?.contains(index) == true,
                            leading: question.leader == index) {
                        toggle(question.idx, index)
                    }
                }
                if plan.isHost {
                    // 58.4: change the options without restarting the round.
                    Button("+ Add or remove a \(question.kind == .other ? "option" : question.kind.shortName)") { changing = question }
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Button("See who voted for what ›") { showsEveryone = true }
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                }
            }
        }
        if plan.isHost { whosIn(plan) }
        Button(busy ? "One sec…" : plan.iVotedOnOpen ? "Update my votes" : "Send my votes 🎉") { sendVotes(plan) }
            .buttonStyle(FunButtonStyle())
            .disabled(busy || !votesChanged(plan) || !allPicked(plan))
            .opacity(votesChanged(plan) && allPicked(plan) ? 1 : 0.5)
        if plan.iVotedOnOpen && !votesChanged(plan) {
            Text("✅ Your vote’s in. You can change it until the round ends.")
                .font(.footnote).foregroundStyle(Theme.secondaryText).frame(maxWidth: .infinity)
        }
        if plan.isHost && plan.advance == .manual { hostButtons(plan) }
        if !plan.isHost && plan.iVotedOnOpen { nudgeHostButton(plan).frame(maxWidth: .infinity) }
    }

    private func whosIn(_ plan: SharedPlan) -> some View {
        PlanCard(title: nil) {
            HStack {
                Text("👥 Who’s in · \(plan.people.count)").font(.body.weight(.heavy))
                Spacer()
                Button("See everyone ›") { showsEveryone = true }.font(.subheadline.weight(.semibold))
            }
            HStack(alignment: .top, spacing: 8) {
                ForEach(plan.people.prefix(5)) { person in
                    VStack(spacing: 3) {
                        Avatar(name: person.name, id: person.accountId ?? person.id, size: 40)
                            .overlay(alignment: .bottomTrailing) {
                                if !person.voted { Text("⏳").font(.caption2) }
                            }
                        Text(person.name).font(.caption2).lineLimit(1)
                    }
                    .frame(width: 52)
                }
                if plan.people.count > 5 {
                    Text("+\(plan.people.count - 5)")
                        .font(.footnote.weight(.bold))
                        .frame(width: 40, height: 40)
                        .background(Theme.surfaceSecondary, in: Circle())
                }
            }
            if plan.link != nil {
                // O2: trust is fine, but the host should know.
                let guests = plan.people.filter(\.guest).count
                Text("🔗 \(guests == 0 ? "No one" : guests == 1 ? "1 person" : "\(guests) people") came by the link. Anyone with it can vote, even twice with another name.")
                    .font(.footnote).foregroundStyle(Theme.secondaryText)
            }
        }
    }

    private func hostButtons(_ plan: SharedPlan) -> some View {
        HStack(spacing: 10) {
            Button("👋 Nudge · \(plan.nudgesLeft ?? 0) left") { run { try await plans.nudge(plan) } }
                .buttonStyle(PlainPlanButtonStyle())
                .disabled(busy || (plan.nudgesLeft ?? 0) == 0)
            Button(plan.roundNumber < plan.rounds ? "Next round ⏭" : "Close the poll") { run { try await plans.nextRound(plan) } }
                .buttonStyle(PlainPlanButtonStyle())
                .disabled(busy)
        }
    }

    // MARK: - 34.20 No clear win

    @ViewBuilder
    private func stuck(_ plan: SharedPlan) -> some View {
        if let question = plan.questions.first(where: { $0.winner == nil }) {
            let order = question.options.indices.sorted { question.votes($0) > question.votes($1) }
            if let best = order.first {
                PlanCard(title: nil) {
                    VStack(spacing: 6) {
                        Text("🏆").font(.system(size: 40))
                        Text("MOST VOTES").font(.caption.weight(.heavy)).tracking(0.5).foregroundStyle(Theme.primary)
                        Text(question.options[best].label).font(.system(size: 30, weight: .black))
                        FaceStack(people: faces(question.options[best], in: plan), size: 26, limit: 6)
                        Text("\(question.votes(best)) of ~\(plan.expected) · a clear win needed \(plan.clearWinAt)")
                            .font(.footnote).foregroundStyle(Theme.secondaryText)
                    }
                    .frame(maxWidth: .infinity)
                }
                if plan.isHost {
                    if question.votes(best) > 0 {
                        Button("Go with \(question.options[best].label) 🎉") {
                            run { try await plans.decide(plan, question: question.idx, .top) }
                        }
                        .buttonStyle(FunButtonStyle())
                        .disabled(busy)
                    }
                    if question.options.count > 3 {
                        stuckRow("🔁", "Poll the top 3",
                                 order.prefix(3).map { question.options[$0].label }.joined(separator: ", ") + " · a quick re-vote") {
                            run { try await plans.decide(plan, question: question.idx, .topThree) }
                        }
                    }
                    stuckRow("✋", "Pick one myself", "Any option, even one with fewer votes") { picking = question }
                        .confirmationDialog("Pick one", isPresented: Binding(get: { picking != nil }, set: { if !$0 { picking = nil } }),
                                            titleVisibility: .visible) {
                            ForEach(Array(question.options.enumerated()), id: \.offset) { index, option in
                                Button(option.label) { run { try await plans.decide(plan, question: question.idx, .pick(index)) } }
                            }
                        }
                    stuckRow("✏️", "Change the options", "Add new ones and vote again") { changing = question }
                }
            }
        }
        if !plan.isHost {
            PlanCard(title: nil) {
                Text("\(plan.host.name) is picking what’s next. Check back soon.")
                    .font(.body.weight(.semibold))
                nudgeHostButton(plan)
            }
        }
    }

    /// O4: a stuck vote, or rounds the host moves by hand: anyone on it can 👋 the host, once a round.
    @ViewBuilder
    private func nudgeHostButton(_ plan: SharedPlan) -> some View {
        if plan.me.canNudgeHost == true {
            Button("👋 Nudge \(plan.host.name) to move it along") { run { try await plans.nudgeHost(plan) } }
                .font(.subheadline.weight(.semibold))
                .disabled(busy)
        }
    }

    private func stuckRow(_ icon: String, _ title: String, _ detail: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Text(icon).font(.title2)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.body.weight(.bold)).foregroundStyle(Theme.text)
                    Text(detail).font(.footnote).foregroundStyle(Theme.secondaryText)
                }
                Spacer()
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Theme.secondaryText)
            }
            .padding(14)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(busy)
    }

    // MARK: - 34.16 Decided

    @ViewBuilder
    private func decided(_ plan: SharedPlan) -> some View {
        let me = Account.shared.accountId
        let showsButton = plan.showsOnMyWay(me: me)
        let anyOnTheWay = plan.going.contains { plan.isOnTheWay($0) }
        if showsButton {
            onMyWayButton(plan, me: me)
        }
        if let change = plan.change, !plan.isHost, plan.me.rsvp == nil || plan.me.oldRsvp != nil {
            changeCard(plan, change)
        } else {
        PlanCard(title: plan.isHost ? "You’re hosting" : "Are you going?") {
            HStack(spacing: 8) {
                rsvpButton(plan, .yes, "✅ Yes")
                rsvpButton(plan, .maybe, "🤔 Maybe")
                rsvpButton(plan, .no, "❌ No")
            }
            Text(rsvpNote(plan)).font(.footnote).foregroundStyle(Theme.secondaryText)
        }
        }
        addressCard(plan)
        if showsButton || anyOnTheWay {
            // 45.3: right before it starts, everyone's answer, with who's on the way.
            Button { showsEveryone = true } label: {
                PlanCard(title: "Who’s coming") {
                    ForEach(plan.people.filter { $0.rsvp == .yes || $0.rsvp == .maybe }) { person in
                        comingRow(person, in: plan, me: me)
                    }
                }
            }
            .buttonStyle(.plain)
        } else {
        Button { showsEveryone = true } label: {
            PlanCard(title: nil) {
                Text("Who’s going · \(plan.going.count)").font(.body.weight(.heavy)).foregroundStyle(Theme.text)
                HStack(spacing: 8) {
                    FaceStack(people: plan.going.map { (id: $0.accountId ?? $0.id, name: $0.name) }, size: 30, limit: 7)
                    Text([plan.going.count > 7 ? "+\(plan.going.count - 7)" : nil,
                          plan.maybe.isEmpty ? nil : "\(plan.maybe.count) maybe"].compactMap { $0 }.joined(separator: " · "))
                        .font(.footnote).foregroundStyle(Theme.secondaryText)
                    Spacer()
                    Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Theme.secondaryText)
                }
            }
        }
        .buttonStyle(.plain)
        }
        if plan.me.rsvp == .yes {
            Label("It’s on your calendar", systemImage: "calendar")
                .font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(Theme.surface, in: Capsule())
        }
    }

    // MARK: - 45 On my way

    @ViewBuilder
    private func onMyWayButton(_ plan: SharedPlan, me: String?) -> some View {
        let sent = plan.people.contains { $0.accountId == me && plan.isOnTheWay($0) }
        let others = plan.going.filter { $0.accountId != me }.map(\.name)
        VStack(spacing: 6) {
            Button {
                run { try await plans.onMyWay(plan) }
            } label: {
                Text(sent ? "🚗 You’re on the way ✓" : "🚗 I’m on my way")
                    .font(.body.weight(.bold))
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .foregroundStyle(sent ? Theme.text : Theme.onPrimary)
                    .background(sent ? AnyShapeStyle(Theme.surfaceSecondary) : AnyShapeStyle(PlanLook.buttonGradient), in: Capsule())
            }
            .buttonStyle(.plain)
            .disabled(busy || sent)
            Text(sent ? "Told \(PlanText.names(others))." : "Tells \(PlanText.names(others)). Never where you are.")
                .font(.footnote).foregroundStyle(Theme.secondaryText)
                .multilineTextAlignment(.center)
        }
    }

    private func comingRow(_ person: SharedPlan.Person, in plan: SharedPlan, me: String?) -> some View {
        HStack(spacing: 10) {
            Avatar(name: person.name, id: person.accountId ?? person.id, size: 30)
            VStack(alignment: .leading, spacing: 1) {
                Text(person.name).font(.body.weight(.bold)).foregroundStyle(Theme.text)
                Text((person.rsvp == .yes ? "Going" : "Maybe") + (person.accountId == me ? " (you)" : ""))
                    .font(.caption).foregroundStyle(Theme.secondaryText)
            }
            Spacer()
            if plan.isOnTheWay(person) {
                Text("🚗 On the way")
                    .font(.caption.weight(.heavy))
                    .foregroundStyle(Theme.primary)
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(Theme.primary.opacity(0.14), in: Capsule())
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }

    /// 58.3: the host changed the day or time. One update in the same plan, asking again.
    private func changeCard(_ plan: SharedPlan, _ change: SharedPlan.Change) -> some View {
        PlanCard(title: nil) {
            HStack(spacing: 8) {
                Avatar(name: change.by, id: plan.host.id, size: 28)
                Text("**\(change.by)** changed the \(change.what == "when" ? "day and time" : change.what)")
                    .font(.subheadline)
            }
            HStack(spacing: 6) {
                Text(change.from).strikethrough().foregroundStyle(Theme.secondaryText)
                Text("→")
                Text(change.to).font(.body.weight(.heavy))
            }
            if let old = plan.me.oldRsvp {
                // O8: what they said stays, so the plan stays on their calendar at the new time.
                Text("You’re still down as \(old == .yes ? "Going" : old == .maybe ? "Maybe" : "Can’t go"). Still OK?")
                    .font(.footnote).foregroundStyle(Theme.secondaryText)
            }
            HStack(spacing: 8) {
                rsvpButton(plan, .yes, plan.me.oldRsvp == .yes ? "Still going" : "✅ Yes")
                rsvpButton(plan, .maybe, "🤔 Maybe")
                rsvpButton(plan, .no, "❌ Can’t")
            }
        }
    }

    private func rsvpButton(_ plan: SharedPlan, _ answer: SharedPlan.Rsvp, _ label: String) -> some View {
        let on = plan.me.rsvp == answer
        return Button {
            run {
                try await plans.rsvp(plan, answer)
                if answer == .yes, let fresh = plans.plan(plan.id), YoureGoingSheet.strangers(in: fresh).count > 0 {
                    showsGoing = true
                }
            }
        } label: {
            Text(label)
                .font(.subheadline.weight(.bold))
                .frame(maxWidth: .infinity, minHeight: 44)
                .foregroundStyle(on ? Theme.onPrimary : Theme.text)
                .background(on ? AnyShapeStyle(PlanLook.buttonGradient) : AnyShapeStyle(Theme.surfaceSecondary), in: Capsule())
        }
        .buttonStyle(.plain)
        .disabled(busy)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func rsvpNote(_ plan: SharedPlan) -> String {
        let voted = plan.questions.compactMap { question -> String? in
            guard let winner = question.winner, plan.myVotes(question).contains(winner) else { return nil }
            return question.options[winner].label
        }
        if let rsvp = plan.me.rsvp, !voted.isEmpty {
            let word = rsvp == .yes ? "Yes" : rsvp == .maybe ? "Maybe" : "No"
            return "You voted for \(voted.joined(separator: " and ")), so you’re a \(word). Change it anytime."
        }
        return "Change it anytime. \(plan.isHost ? "Your guests" : plan.host.name) hear\(plan.isHost ? "" : "s") your answer."
    }

    @ViewBuilder
    private func addressCard(_ plan: SharedPlan) -> some View {
        if let address = plan.address {
            PlanCard(title: nil) {
                Text("📍 \(address)").font(.body.weight(.semibold))
                if let url = PlanText.mapsURL(address) {
                    Link(destination: url) {
                        Label("Directions", systemImage: "arrow.triangle.turn.up.right.diamond")
                            .font(.subheadline.weight(.semibold))
                    }
                }
            }
        } else if let area = plan.area {
            PlanCard(title: nil) {
                Text("📍 \(area)").font(.body.weight(.semibold))
                Text("\(plan.host.name) shares the address once \(plan.host.name) says yes.")
                    .font(.footnote).foregroundStyle(Theme.secondaryText)
                if plan.me.askedAddress {
                    Text("✅ You asked for the address").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.primary)
                } else {
                    Button("Ask for the address") { run { try await plans.askAddress(plan) } }
                        .font(.subheadline.weight(.semibold))
                        .disabled(busy)
                }
            }
        }
    }

    // MARK: - The menu

    private func menu(_ plan: SharedPlan) -> some View {
        Menu {
            if plan.isHost {
                Button { editing = true } label: { Label("Edit plan", systemImage: "pencil") }
                if let url = plans.shareURL(for: plan) {
                    ShareLink(item: url) { Label("Share the link", systemImage: "link") }
                }
                if plan.state == .voting, plan.mode == .rounds, plan.rounds > 1 {
                    if plan.advance == .manual {
                        Button { run { try await plans.setAdvance(plan, .auto) } } label: {
                            Label("Move rounds automatically", systemImage: "sparkles")
                        }
                    } else {
                        Button { run { try await plans.setAdvance(plan, .manual) } } label: {
                            Label("I’ll move it along", systemImage: "hand.raised")
                        }
                    }
                }
                Button { showsEveryone = true } label: { Label("Everyone", systemImage: "person.2") }
                if plan.mode != .rsvp, !plan.questions.isEmpty {
                    Button { confirmsRestart = true } label: {
                        Label("Start over with a new vote", systemImage: "arrow.counterclockwise")
                    }
                }
                Button(role: .destructive) { confirmsCancel = true } label: { Label("Cancel the plan", systemImage: "xmark.circle") }
            } else {
                Button { showsEveryone = true } label: { Label("Everyone", systemImage: "person.2") }
                Button(role: .destructive) { confirmsLeave = true } label: { Label("Leave this plan", systemImage: "rectangle.portrait.and.arrow.right") }
            }
        } label: {
            Image(systemName: "ellipsis.circle")
        }
        .accessibilityLabel("More")
        .confirmationDialog("Cancel \(plan.title)?", isPresented: $confirmsCancel, titleVisibility: .visible) {
            Button("Cancel the plan", role: .destructive) { run { try await plans.cancel(plan) } }
            Button("Keep it", role: .cancel) {}
        } message: {
            Text("Everyone on it hears it’s off.")
        }
        .confirmationDialog("Start over with a new vote?", isPresented: $confirmsRestart, titleVisibility: .visible) {
            Button("Start over") { run { try await plans.restart(plan) } }
            Button("Keep it as it is", role: .cancel) {}
        } message: {
            Text("Same plan and questions, but everyone votes again. Votes and answers so far are cleared. To just fix the day, time or name, use Edit plan instead.")
        }
        .confirmationDialog("Leave \(plan.title)?", isPresented: $confirmsLeave, titleVisibility: .visible) {
            Button("Leave", role: .destructive) {
                run {
                    try await plans.leave(plan)
                    dismiss()
                }
            }
        } message: {
            Text("Your votes come off, and it leaves your calendar.")
        }
    }

    // MARK: - Helpers

    private func faces(_ option: SharedPlan.Option, in plan: SharedPlan) -> [(id: String, name: String)] {
        (option.voters ?? []).compactMap { voter in plan.person(voter).map { (id: $0.accountId ?? $0.id, name: $0.name) } }
    }

    private func startPicks(_ plan: SharedPlan, force: Bool = false) {
        let key = "\(plan.id)-\(plan.round)"
        guard force || pickedFor != key else { return }
        pickedFor = key
        picks = Dictionary(uniqueKeysWithValues: plan.openQuestions.map { ($0.idx, Set(plan.myVotes($0))) })
    }

    private func toggle(_ question: Int, _ option: Int) {
        var set = picks[question] ?? []
        if set.contains(option) { set.remove(option) } else { set.insert(option) }
        picks[question] = set
    }

    private func allPicked(_ plan: SharedPlan) -> Bool {
        plan.openQuestions.allSatisfy { !(picks[$0.idx] ?? []).isEmpty }
    }

    private func votesChanged(_ plan: SharedPlan) -> Bool {
        plan.openQuestions.contains { Set(plan.myVotes($0)) != (picks[$0.idx] ?? []) || plan.me.votes[String($0.idx)] == nil }
    }

    private func sendVotes(_ plan: SharedPlan) {
        let votes = Dictionary(uniqueKeysWithValues: plan.openQuestions.map { ($0.idx, (picks[$0.idx] ?? []).sorted()) })
        run { try await plans.vote(plan, votes) }
    }

    private func run(_ work: @escaping () async throws -> Void) {
        busy = true
        Task {
            defer { busy = false }
            do { try await work() } catch { problem = error.localizedDescription }
        }
    }
}

extension SharedPlanDraft: Identifiable {}

extension SharedPlan.Kind {
    /// "day", "time", "place": for "day, then time".
    var shortName: String {
        switch self {
        case .day: "day"
        case .time: "time"
        case .place: "place"
        case .other: "the rest"
        }
    }

    var icon: String {
        switch self {
        case .day: "📅"
        case .time: "⏰"
        case .place: "📍"
        case .other: "🗳"
        }
    }
}

/// Words for plans, kept together so Home, You and the plan page say the same thing.
enum PlanText {
    /// "Angel", "Angel and Sam", "Angel, Sam and Maya", "the others".
    static func names(_ names: [String]) -> String {
        switch names.count {
        case 0: return "the others"
        case 1: return names[0]
        default: return names.dropLast().joined(separator: ", ") + " and " + names[names.count - 1]
        }
    }

    /// "2 days left", "5 hours left", "Less than an hour left".
    static func left(_ deadline: Date?, now: Date = Date()) -> String? {
        guard let deadline else { return nil }
        let seconds = deadline.timeIntervalSince(now)
        guard seconds > 0 else { return nil }
        if seconds < 3600 { return "Less than an hour left" }
        if seconds < 86_400 {
            let hours = Int(seconds / 3600)
            return hours == 1 ? "1 hour left" : "\(hours) hours left"
        }
        let days = Int((seconds / 86_400).rounded(.up))
        return days == 1 ? "1 day left" : "\(days) days left"
    }

    /// "ends Fri", "ends 5 PM".
    static func ends(_ deadline: Date?, now: Date = Date()) -> String? {
        guard let deadline, deadline > now else { return nil }
        return Calendar.current.isDate(deadline, inSameDayAs: now)
            ? "ends \(deadline.formatted(.dateTime.hour()))"
            : "ends \(deadline.formatted(.dateTime.weekday(.abbreviated)))"
    }

    /// "Sun, Dec 20 · 11 AM", from the decided day and time.
    static func when(_ plan: SharedPlan) -> String {
        guard let start = plan.start else { return plan.summary }
        var calendar = Calendar.current
        calendar.timeZone = TimeZone(identifier: plan.tz) ?? .current
        var style = Date.FormatStyle.dateTime.weekday(.abbreviated).month(.abbreviated).day()
        style.timeZone = calendar.timeZone
        let day = start.date.formatted(style)
        return start.allDay ? day : "\(day) · \(plan.final.time?.label ?? "")"
    }

    static func mapsURL(_ address: String) -> URL? {
        var parts = URLComponents(string: "https://maps.apple.com/")
        parts?.queryItems = [URLQueryItem(name: "daddr", value: address)]
        return parts?.url
    }
}

// MARK: - 34.14 Everyone

struct PlanPeopleSheet: View {
    let planId: String
    @Environment(\.dismiss) private var dismiss
    @State private var plans = SharedPlans.shared
    @State private var friends = Friends.shared
    @State private var filter: Filter = .all
    @State private var removing: SharedPlan.Person?
    @State private var problem: String?

    init(plan: SharedPlan) { planId = plan.id }

    enum Filter: Hashable { case all, option(Int), notYet }

    var body: some View {
        NavigationStack {
            if let plan = plans.plan(planId) {
                List {
                    if !filters(plan).isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 6) {
                                ForEach(filters(plan), id: \.0) { item in
                                    PlanChip(text: item.1, selected: filter == item.0) { filter = item.0 }
                                }
                            }
                        }
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
                    }
                    ForEach(shown(plan)) { person in
                        if isStranger(person) {
                            NavigationLink { PlanPersonView(person: person, planId: plan.id) } label: { row(person, in: plan) }
                                .listRowBackground(Theme.surface)
                        } else {
                            row(person, in: plan)
                        }
                    }
                    if let problem {
                        Text(problem).font(.footnote).foregroundStyle(Theme.error)
                    }
                }
                .scrollContentBackground(.hidden)
                .background(Theme.background)
                .navigationTitle("Everyone · \(plan.people.count)")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() }.fontWeight(.semibold) }
                }
                .confirmationDialog("Remove \(removing?.name ?? "")?",
                                    isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
                                    titleVisibility: .visible) {
                    Button("Remove from plan", role: .destructive) {
                        guard let person = removing else { return }
                        Task {
                            do { try await plans.remove(person, from: plan) } catch { problem = error.localizedDescription }
                        }
                    }
                } message: {
                    Text("Their votes come off. They aren’t told.")
                }
            }
        }
        .tint(Theme.primary)
    }

    /// The question the chips are about: the open one, else the last one decided.
    private func question(_ plan: SharedPlan) -> SharedPlan.Question? {
        plan.openQuestions.first ?? plan.questions.last { $0.winner != nil } ?? plan.questions.first
    }

    private func filters(_ plan: SharedPlan) -> [(Filter, String)] {
        guard plan.state != .decided, let question = question(plan) else { return [] }
        var list: [(Filter, String)] = [(.all, "All")]
        for (index, option) in question.options.enumerated() where question.votes(index) > 0 {
            list.append((.option(index), "\(option.label) · \(question.votes(index))"))
        }
        let waiting = plan.people.filter { !$0.voted }.count
        if waiting > 0 && plan.state == .voting { list.append((.notYet, "⏳ Not yet · \(waiting)")) }
        return list
    }

    private func shown(_ plan: SharedPlan) -> [SharedPlan.Person] {
        switch filter {
        case .all: return plan.people
        case .notYet: return plan.people.filter { !$0.voted }
        case .option(let index):
            let voters = Set(question(plan)?.options[safe: index]?.voters ?? [])
            return plan.people.filter { voters.contains($0.id) }
        }
    }

    private func detail(_ person: SharedPlan.Person, in plan: SharedPlan) -> String {
        if plan.state == .decided {
            switch person.rsvp {
            case .yes: return plan.isOnTheWay(person) ? "✅ Going · 🚗 On the way" : "✅ Going"
            case .maybe: return "🤔 Maybe"
            case .no: return "❌ Can’t make it"
            case nil: return person.host ? "Hosting" : "Hasn’t said yet"
            }
        }
        guard let question = question(plan) else { return "" }
        let picked = question.options.enumerated().filter { $0.element.voters?.contains(person.id) == true }.map(\.element.label)
        if picked.isEmpty { return person.voted ? "✓ Voted" : "⏳ Hasn’t voted yet" }
        return "✓ " + picked.joined(separator: ", ")
    }

    /// On wait., on this plan, not me and not my friend (the host included).
    private func isStranger(_ person: SharedPlan.Person) -> Bool {
        guard let id = person.accountId, !person.guest, id != Account.shared.accountId else { return false }
        return friends.friend(id) == nil
    }

    private func row(_ person: SharedPlan.Person, in plan: SharedPlan) -> some View {
        let stranger = isStranger(person)
        return HStack(spacing: 12) {
            Avatar(name: person.name, id: person.accountId ?? person.id, size: 36)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(person.name).font(.body.weight(.semibold))
                    if person.host { PlanTag(text: "HOST") }
                    if person.guest { PlanTag(text: "GUEST") }
                    if stranger && !person.host { PlanTag(text: "NOT FRIENDS") }
                }
                Text(detail(person, in: plan) + (person.wantsAddress == true && person.addressOk != true ? " · wants the address" : ""))
                    .font(.footnote).foregroundStyle(Theme.secondaryText)
            }
            Spacer(minLength: 4)
            if plan.isHost, person.wantsAddress == true, person.addressOk != true {
                Button("📍 Approve") {
                    Task {
                        do { try await plans.approveAddress(for: person, in: plan) } catch { problem = error.localizedDescription }
                    }
                }
                .font(.footnote.weight(.semibold))
                .buttonStyle(.bordered)
                .buttonBorderShape(.capsule)
            }
            if plan.isHost && !person.host {
                Menu {
                    Button("Remove from plan", role: .destructive) { removing = person }
                } label: {
                    Image(systemName: "ellipsis").foregroundStyle(Theme.secondaryText).frame(width: 30, height: 30)
                }
                .accessibilityLabel("More for \(person.name)")
            }
        }
        .listRowBackground(Theme.surface)
    }
}

extension Array {
    subscript(safe index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}

// MARK: - 34.21 You're going

struct YoureGoingSheet: View {
    let planId: String
    @Environment(\.dismiss) private var dismiss
    @State private var plans = SharedPlans.shared
    @State private var friends = Friends.shared
    @State private var asked: Set<String> = []
    @State private var problem: String?

    init(plan: SharedPlan) { planId = plan.id }

    /// People going (or maybe) who are on wait. but aren't my friends yet. Guests aren't shown.
    @MainActor
    static func strangers(in plan: SharedPlan) -> [SharedPlan.Person] {
        let me = Account.shared.accountId
        return plan.people.filter { person in
            guard let id = person.accountId, !person.guest, id != me, person.rsvp == .yes || person.rsvp == .maybe else { return false }
            return Friends.shared.friend(id) == nil
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    if let plan = plans.plan(planId) {
                        PlanHero(title: "You’re going!", emoji: "🎉", subtitle: "\(plan.title) · \(PlanText.when(plan))") {
                            HeroPill(text: "📅 Added to your calendar")
                        }
                        let people = Self.strangers(in: plan)
                        if !people.isEmpty {
                            PlanCard(title: "👋 Going too, not friends yet") {
                                Text(brand: "They’re on wait. Add them so you can plan together next time.")
                                    .font(.footnote).foregroundStyle(Theme.secondaryText)
                                ForEach(people) { person in
                                    HStack(spacing: 12) {
                                        Avatar(name: person.name, id: person.accountId ?? person.id, size: 38)
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(person.name).font(.body.weight(.semibold))
                                            Text(person.rsvp == .yes ? "✅ Going" : "🤔 Maybe")
                                                .font(.footnote).foregroundStyle(Theme.secondaryText)
                                        }
                                        Spacer()
                                        if asked.contains(person.id) || friends.sent.contains(where: { $0.id == person.accountId }) {
                                            Text("Asked ✓").font(.footnote.weight(.semibold)).foregroundStyle(Theme.secondaryText)
                                        } else {
                                            Button("+ Add friend") { add(person, plan) }
                                                .font(.footnote.weight(.bold))
                                                .buttonStyle(.borderedProminent)
                                                .buttonBorderShape(.capsule)
                                        }
                                    }
                                }
                                Text(brand: "Guests aren’t on wait., so they won’t show here.")
                                    .font(.caption).foregroundStyle(Theme.secondaryText)
                            }
                        }
                        if let problem { Text(problem).font(.footnote).foregroundStyle(Theme.error) }
                        Button("Not now") { dismiss() }
                            .buttonStyle(PlainPlanButtonStyle())
                    }
                }
                .padding(16)
            }
            .background(Theme.background)
        }
        .tint(Theme.primary)
        .presentationDetents([.medium, .large])
    }

    private func add(_ person: SharedPlan.Person, _ plan: SharedPlan) {
        Task {
            do {
                try await plans.befriend(person, on: plan)
                asked.insert(person.id)
            } catch {
                problem = error.localizedDescription
            }
        }
    }
}

// MARK: - 34.20 Change the options

struct ChangeOptionsSheet: View {
    let planId: String
    let question: SharedPlan.Question
    @Environment(\.dismiss) private var dismiss
    @State private var plans = SharedPlans.shared
    @State private var options: [SharedPlan.Option]
    /// 58.4: while people vote, votes so far stay (no "vote again" for everyone).
    private let keepsVotes: Bool
    @State private var adding = false
    @State private var busy = false
    @State private var problem: String?

    init(plan: SharedPlan, question: SharedPlan.Question) {
        planId = plan.id
        self.question = question
        _options = State(initialValue: question.options.map { .init(label: $0.label, value: $0.value) })
        keepsVotes = plan.state == .voting
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ForEach(options, id: \.label) { option in Text(option.label) }
                        .onDelete { options.remove(atOffsets: $0) }
                    Button("Add an option") { adding = true }
                        .disabled(options.count >= 12)
                } header: {
                    Text("\(question.kind.icon) \(question.text)")
                } footer: {
                    Text(keepsVotes
                         ? "Votes so far stay. Swipe to remove one: only people who picked just that one are asked to vote again."
                         : "Everyone votes on this question again. Swipe to remove one.")
                }
                if let problem { Text(problem).foregroundStyle(Theme.error) }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle(keepsVotes ? "Change the \(question.kind == .other ? "options" : question.kind.shortName + "s")" : "Change the options")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(keepsVotes ? "Save" : "Vote again") { save() }.disabled(options.count < 2 || busy)
                }
            }
            .sheet(isPresented: $adding) {
                AddOptionSheet(kind: question.kind) { option in
                    if !options.contains(where: { $0.label == option.label }) { options.append(option) }
                }
                .presentationDetents([.medium])
            }
        }
        .tint(Theme.primary)
    }

    private func save() {
        guard let plan = plans.plan(planId) else { return dismiss() }
        busy = true
        Task {
            defer { busy = false }
            do {
                if keepsVotes {
                    let labels = Set(options.map(\.label))
                    let remove = question.options.indices.filter { !labels.contains(question.options[$0].label) }
                    let before = Set(question.options.map(\.label))
                    try await plans.editOptions(plan, question: question.idx,
                                                add: options.filter { !before.contains($0.label) }, remove: remove)
                } else {
                    try await plans.decide(plan, question: question.idx, .options(options))
                }
                dismiss()
            } catch {
                problem = error.localizedDescription
            }
        }
    }
}

// MARK: - 34.9 Someone on the plan who isn't my friend

struct PlanPersonView: View {
    let person: SharedPlan.Person
    let planId: String
    @State private var plans = SharedPlans.shared
    @State private var friends = Friends.shared
    @State private var asked = false
    @State private var blocking = false
    @State private var reporting = false
    @State private var problem: String?

    private var asFriend: Friends.Friend { Friends.Friend(id: person.accountId ?? "", name: person.name) }

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                Avatar(name: person.name, id: person.accountId ?? person.id, size: 96)
                    .padding(.top, 20)
                Text(person.name).font(.system(size: 28, weight: .black))
                if let plan = plans.plan(planId) {
                    Text("On \(plan.fullTitle) with you · not your friend")
                        .font(.subheadline).foregroundStyle(Theme.secondaryText)
                }
                if asked || friends.sent.contains(where: { $0.id == person.accountId }) {
                    Text("Friend request sent ✓")
                        .font(.body.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 52)
                        .background(Theme.surface, in: Capsule())
                } else {
                    Button("Add friend") { add() }.buttonStyle(FunButtonStyle())
                }
                HStack(spacing: 10) {
                    Button("Block") { blocking = true }.buttonStyle(PlainPlanButtonStyle())
                    Button("Report") { reporting = true }.buttonStyle(PlainPlanButtonStyle())
                }
                if let problem { Text(problem).font(.footnote).foregroundStyle(Theme.error) }
                Text("You both see each other on this plan. Until you’re friends, neither of you can add the other to plans, ask them to do things, or see their free time.")
                    .font(.footnote).foregroundStyle(Theme.secondaryText).multilineTextAlignment(.center)
            }
            .padding(16)
        }
        .background(Theme.background)
        .navigationTitle(person.name)
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $blocking) { BlockSheet(person: asFriend) }
        .sheet(isPresented: $reporting) { ReportSheet(person: asFriend) }
    }

    private func add() {
        guard let plan = plans.plan(planId) else { return }
        Task {
            do {
                try await plans.befriend(person, on: plan)
                asked = true
            } catch {
                problem = error.localizedDescription
            }
        }
    }
}
