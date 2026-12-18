import SwiftUI

/// The You tab's shared plans (34.26): a button to make one, then the plans you host and
/// the ones you're on. Hidden when shared plans can't work (test mode, not signed in).
struct PlansSection: View {
    @State private var plans = SharedPlans.shared
    @State private var making = false

    var body: some View {
        if plans.isAvailable {
            Section {
                Button {
                    making = true
                } label: {
                    Label("New shared plan", systemImage: "checklist")
                        .font(.body.weight(.semibold))
                }
            } footer: {
                Text("🗳 Vote on the day, time or place with friends, or anyone with a link.")
            }
            .sheet(isPresented: $making, onDismiss: { Task { await plans.load() } }) {
                NewPlanView()
            }
            .task { await plans.load() }

            if !plans.hosting.isEmpty {
                Section("You’re hosting") {
                    ForEach(plans.hosting) { PlanRow(plan: $0) }
                }
            }
            if !plans.joined.isEmpty {
                Section("You’re on") {
                    ForEach(plans.joined) { PlanRow(plan: $0) }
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
            let round = plan.mode == .rounds && plan.rounds > 1 ? "Round \(plan.round) of \(plan.rounds)" : "Voting"
            if needsMe { return "\(round) · your vote" }
            return "\(round) · \(plan.voters.count) voted"
        }
    }
}
