import StoreKit
import SwiftUI

/// wait. Plus and Plus + Photos: what each adds, the prices from the App Store, buy,
/// restore, manage. Free stays the whole planner; this is only the extras.
struct PlusView: View {
    @State private var membership = Membership.shared
    @Environment(\.purchase) private var purchase
    @Environment(\.dismiss) private var dismiss
    @State private var yearly = true
    @State private var buying: String?
    @State private var problem: String?
    @State private var manages = false
    @State private var account = Account.shared

    private struct Plan: Identifiable {
        let id: Membership.Tier
        let name: String
        let adds: [String]
    }

    private let plans = [
        Plan(id: .plus, name: "wait. Plus", adds: [
            "The smart AI chat, for planning and thinking out loud",
            "Send photos and screenshots in the chat",
            "Talk your day through in the evening debrief",
        ]),
        Plan(id: .photos, name: "wait. Plus + Photos", adds: [
            "Everything in Plus",
            "Add photos to anything on your lists",
            "Photo diaries: a picture for each day's entry",
        ]),
    ]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Text("Free is the whole planner: plans, lists, habits, reminders and friends, with no limits, plus 20 chat messages a day. These add the extras.")
                        .foregroundStyle(Theme.secondaryText)

                    if account.isOwner { viewAsPicker }

                    if let line = statusLine {
                        Text(line)
                            .font(.subheadline.weight(.semibold))
                            .padding(12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Theme.primarySoft, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }

                    if !membership.isComp && !beforeLaunch {
                        Picker("Billing", selection: $yearly) {
                            Text("Yearly").tag(true)
                            Text("Monthly").tag(false)
                        }
                        .pickerStyle(.segmented)

                        ForEach(plans) { plan in card(plan) }

                        if membership.productsMissing {
                            HStack {
                                Text("Prices aren't available right now.")
                                    .font(.footnote)
                                    .foregroundStyle(Theme.secondaryText)
                                Button("Try again") { Task { await membership.loadProducts() } }
                                    .font(.footnote.weight(.semibold))
                            }
                        }

                        if let problem {
                            Text(problem).font(.footnote).foregroundStyle(Theme.secondaryText)
                        }

                        HStack(spacing: 20) {
                            Button("Restore purchases") { Task { problem = await membership.restore() } }
                            if membership.status?.why == .subscription {
                                Button("Manage") { manages = true }
                            }
                        }
                        .font(.subheadline.weight(.semibold))

                        Text("Subscriptions renew automatically until you cancel, at least 24 hours before the period ends, in Settings › Apple Account › Subscriptions. Payment goes to your Apple Account.")
                            .font(.footnote)
                            .foregroundStyle(Theme.secondaryText)
                        HStack(spacing: 16) {
                            Link("Terms of Use", destination: URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!)
                            Link("Privacy policy", destination: URL(string: "https://waitplanner.com/privacy")!)
                        }
                        .font(.footnote.weight(.semibold))
                    }
                }
                .padding()
            }
            .background(Theme.background)
            .navigationTitle(Text(brand: "wait. Plus"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            .manageSubscriptionsSheet(isPresented: $manages)
            .task {
                await membership.loadProducts()
                await membership.refresh()
            }
        }
    }

    /// Only my account sees this: the app, the chat's limits and this screen as each plan.
    private var viewAsPicker: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("View the app as").font(.subheadline.weight(.semibold))
            Picker("View the app as", selection: $membership.viewAs) {
                Text("Me").tag(Membership.Tier?.none)
                Text("Free").tag(Membership.Tier?.some(.free))
                Text("Plus").tag(Membership.Tier?.some(.plus))
                Text("+ Photos").tag(Membership.Tier?.some(.photos))
            }
            .pickerStyle(.segmented)
            Text("Only you see this. Purchases on TestFlight are free tests.")
                .font(.footnote)
                .foregroundStyle(Theme.secondaryText)
        }
        .padding(12)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    /// Before a launch date is set on the server (a beta with no end date yet), there's nothing to buy.
    private var beforeLaunch: Bool {
        membership.previewing == nil && membership.status?.why == .beta && membership.status?.until == nil
    }

    private var statusLine: String? {
        if membership.previewing != nil { return nil }
        switch membership.status?.why {
        case .owner, .comp: return "You have everything, free. No subscription needed."
        case .beta: return membership.untilText ?? "Everyone has everything while wait. is in beta. Nothing to buy yet."
        case .subscription:
            let name = membership.tier == .photos ? "Plus + Photos" : "Plus"
            return "You have \(name)." + (membership.untilText.map { " \($0)." } ?? "")
        default: return nil
        }
    }

    private func product(for tier: Membership.Tier) -> Product? {
        let id = "com.waitplanner.wait.\(tier.rawValue).\(yearly ? "yearly" : "monthly")"
        return membership.products.first { $0.id == id }
    }

    private func card(_ plan: Plan) -> some View {
        let product = product(for: plan.id)
        let current = membership.status?.why == .subscription && membership.tier == plan.id
        return VStack(alignment: .leading, spacing: 10) {
            Text(brand: plan.name).font(.title3.weight(.bold))
            ForEach(plan.adds, id: \.self) { line in
                Label(line, systemImage: "checkmark")
                    .font(.subheadline)
            }
            Button {
                guard let product else { return }
                Task { await buy(product) }
            } label: {
                Text(current ? "Your plan" : product.map { "\($0.displayPrice) a \(yearly ? "year" : "month")" }
                     ?? (membership.productsMissing ? "Not available yet" : "Loading…"))
                    .font(.body.weight(.bold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .foregroundStyle(Theme.background)
                    .background(Theme.primary, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            .buttonStyle(.plain)
            .disabled(product == nil || current || buying != nil)
            .opacity(product == nil || current ? 0.6 : 1)
        }
        .padding()
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private func buy(_ product: Product) async {
        buying = product.id
        problem = nil
        defer { buying = nil }
        do {
            let result = try await purchase(product)
            if await membership.purchased(result) {
                Haptics.success()
            } else if case .pending = result {
                problem = "Waiting for approval. It turns on once it goes through."
            }
        } catch {
            problem = "Couldn't finish that. Try again in a bit."
        }
    }
}
