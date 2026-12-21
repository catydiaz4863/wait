import SwiftUI

/// The You tab's shared plans (34.26): a button to make one, then the plans you host and
/// the ones you're on. Hidden when shared plans can't work (test mode, not signed in).
struct PlansSection: View {
    @State private var plans = SharedPlans.shared
    @State private var making = false
    @State private var opened: OpenPlan?

    var body: some View {
        if plans.isAvailable {
            Section {
                Button {
                    making = true
                } label: {
                    Label("🎊 New occasion", systemImage: "sparkles")
                        .font(.body.weight(.semibold))
                }
            } header: {
                Text("🎊 Occasions")
            } footer: {
                Text("A party, a trip, a posada: set the day or let friends vote. Anyone with a link can come too.")
            }
            .sheet(isPresented: $making, onDismiss: { Task { await plans.load() } }) {
                NewPlanView()
            }
            .task { await plans.load() }
            .sheet(item: $opened) { PlanView(planId: $0.id) }

            if !plans.hosting.isEmpty {
                Section("You’re hosting") {
                    ForEach(plans.hosting) { plan in Button { opened = OpenPlan(id: plan.id) } label: { PlanRow(plan: plan) } }
                }
            }
            if !plans.joined.isEmpty {
                Section("You’re on") {
                    ForEach(plans.joined) { plan in Button { opened = OpenPlan(id: plan.id) } label: { PlanRow(plan: plan) } }
                }
            }
        }
    }
}

/// One plan: its emoji, name, where it's at, and who's in.
struct PlanRow: View {
    let plan: SharedPlan

    var body: some View {
        HStack(spacing: 12) {
            Text(plan.emoji.isEmpty ? "🗳" : plan.emoji)
                .font(.system(size: 22))
                .frame(width: 40, height: 40)
                .background(Theme.primarySoft, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(plan.title).font(.body.weight(.semibold)).foregroundStyle(Theme.text)
                Text(status).font(.footnote).foregroundStyle(needsMe ? Theme.primary : Theme.secondaryText)
            }
            Spacer(minLength: 4)
            FaceStack(people: shown.map { (id: $0.accountId ?? $0.id, name: $0.name) }, size: 22, limit: 3)
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }

    private var shown: [SharedPlan.Person] {
        plan.state == .decided ? plan.going : plan.voters
    }

    private var needsMe: Bool { plan.state == .voting && !plan.iVotedOnOpen }

    /// "Round 2 of 3 · your vote", "Sat Dec 20 · 7 PM · 6 going".
    private var status: String {
        switch plan.state {
        case .decided:
            return "\(plan.summary) · \(plan.going.count) going"
        case .stuck:
            return plan.isHost ? "No clear win · your pick" : "\(plan.host.name) is picking"
        case .cancelled:
            return "Cancelled"
        case .voting:
            let round = plan.mode == .rounds && plan.rounds > 1 ? "Round \(plan.roundNumber) of \(plan.rounds)" : "Voting"
            if needsMe { return "\(round) · your vote" }
            return "\(round) · \(plan.voters.count) voted"
        }
    }
}

/// A plan to open in a sheet.
struct OpenPlan: Identifiable, Hashable {
    let id: String
}

/// Home's "🗳 YOUR VOTE" card (34.25): polls still open that I'm on, the ones waiting on
/// my vote first. Tap to open the plan.
struct YourVoteSection: View {
    @State private var plans = SharedPlans.shared
    @State private var opened: OpenPlan?

    private var shown: [SharedPlan] {
        let open = plans.plans.filter { $0.state == .voting || ($0.state == .stuck && $0.isHost) }
        return open.filter { !$0.iVotedOnOpen } + open.filter { $0.iVotedOnOpen }
    }

    var body: some View {
        if plans.isAvailable, !shown.isEmpty {
            Section {
                ForEach(shown) { plan in
                    Button { opened = OpenPlan(id: plan.id) } label: { row(plan) }
                        .buttonStyle(.plain)
                }
            } header: {
                Text("🗳 YOUR VOTE · \(shown.count)")
                    .font(.caption.weight(.heavy))
                    .foregroundStyle(Theme.secondaryText)
            }
            .listRowBackground(Theme.surface)
            .sheet(item: $opened) { PlanView(planId: $0.id) }
        }
    }

    private func row(_ plan: SharedPlan) -> some View {
        let needsMe = plan.state == .voting && !plan.iVotedOnOpen
        return HStack(spacing: 10) {
            Avatar(name: plan.host.name, id: plan.host.id, size: 38)
            VStack(alignment: .leading, spacing: 2) {
                Text(plan.fullTitle).font(.body.weight(.bold)).foregroundStyle(Theme.text)
                Text(detail(plan, needsMe: needsMe)).font(.footnote).foregroundStyle(Theme.secondaryText).lineLimit(1)
            }
            Spacer(minLength: 4)
            if needsMe {
                Text("Vote")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(Theme.onPrimary)
                    .padding(.horizontal, 14)
                    .frame(height: 32)
                    .background(Theme.primary, in: Capsule())
            } else {
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Theme.secondaryText)
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    /// "Cat's asking · 📅 Which day? · ends Fri", "✅ You voted · round 2 soon".
    private func detail(_ plan: SharedPlan, needsMe: Bool) -> String {
        let who = plan.isHost ? "You’re asking" : "\(plan.host.name)’s asking"
        if plan.state == .stuck { return "No clear win · your pick" }
        if !needsMe {
            return plan.roundNumber < plan.rounds ? "✅ You voted · round \(plan.roundNumber + 1) soon" : "✅ You voted"
        }
        let question = plan.openQuestions.first.map { "\($0.kind.icon) \($0.text)" }
        return [who, question, PlanText.ends(plan.deadline)].compactMap { $0 }.joined(separator: " · ")
    }
}

/// On a shared plan's details (34.27): who's going, my answer, and a way into the plan.
struct SharedPlanBlock: View {
    let itemId: String
    @State private var plans = SharedPlans.shared
    @State private var opened: OpenPlan?

    var body: some View {
        if let plan = plans.plan(forItem: itemId) {
            Button { opened = OpenPlan(id: plan.id) } label: {
                HStack(spacing: 12) {
                    FaceStack(people: plan.going.map { (id: $0.accountId ?? $0.id, name: $0.name) }, size: 28, limit: 4)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("🎊 \(plan.isHost ? "Your" : "\(plan.host.name)’s") occasion")
                            .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.text)
                        Text("\(plan.going.count) going\(plan.maybe.isEmpty ? "" : " · \(plan.maybe.count) maybe") · RSVP, who’s going")
                            .font(.footnote).foregroundStyle(Theme.secondaryText)
                    }
                    Spacer()
                    Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Theme.secondaryText)
                }
                .padding(14)
                .background(Theme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
            .buttonStyle(.plain)
            .sheet(item: $opened) { PlanView(planId: $0.id) }
        }
    }
}
