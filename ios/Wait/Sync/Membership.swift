import Foundation
import Observation
import StoreKit

/// Free, Plus, or Plus + Photos (backend/src/tiers.ts decides; this mirrors it).
///
/// The backend is the judge: it knows the owner and comp accounts, the beta testers' six
/// months after launch, and which App Store subscriptions are real. The phone sends Apple's
/// signed transactions there after a purchase, a renewal or a restore, and asks what it
/// gets each time the app comes back. Until it has asked once, everything stays open, so
/// nobody is locked out by a slow connection.
@MainActor
@Observable
final class Membership {
    static let shared = Membership()

    enum Tier: String, Codable { case free, plus, photos }
    enum Why: String, Codable { case owner, comp, beta, subscription, free }

    struct Status: Codable, Equatable {
        let tier: Tier
        let why: Why
        /// When the beta or the subscription runs out (ISO time).
        let until: String?
    }

    /// The App Store products, in one subscription group (set up in App Store Connect).
    nonisolated static let productIds = ["plus.monthly", "plus.yearly", "photos.monthly", "photos.yearly"]
        .map { "com.waitplanner.wait.\($0)" }

    private(set) var status: Status?
    private(set) var products: [Product] = []
    /// Asked the App Store and got nothing back (offline, or not set up in App Store Connect yet).
    private(set) var productsMissing = false

    /// The owner only: see the app as Free, Plus or Plus + Photos (nil = as myself).
    /// Kept on this phone; the backend also checks it's the owner before it changes anything.
    var viewAs: Tier? {
        didSet { defaults.set(viewAs?.rawValue, forKey: Self.viewAsKey) }
    }
    /// The plan being viewed as, when the owner picked one.
    var previewing: Tier? { Account.shared.isOwner ? viewAs : nil }

    private let defaults: UserDefaults
    private static let statusKey = "membership.status"
    private static let viewAsKey = "membership.viewAs"
    @ObservationIgnored private var listening: Task<Void, Never>?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let data = defaults.data(forKey: Self.statusKey) {
            status = try? JSONDecoder().decode(Status.self, from: data)
        }
        viewAs = defaults.string(forKey: Self.viewAsKey).flatMap(Tier.init(rawValue:))
    }

    // MARK: - What I get

    var tier: Tier { previewing ?? status?.tier ?? .photos }
    /// The smart chat, photos in the chat, the evening debrief.
    var hasPlus: Bool { tier != .free }
    /// Pictures on list things, Outfit of the day, photo diaries.
    var hasPictures: Bool { tier == .photos }
    /// Free for good (me and the people I added): no paywall, ever.
    var isComp: Bool { previewing == nil && (status?.why == .owner || status?.why == .comp) }

    /// "Free for beta testers until Jul 15, 2027", "Renews Mar 1", or nil.
    var untilText: String? {
        guard let until = status?.until, let date = ISO8601DateFormatter.withFraction.date(from: until)
                ?? ISO8601DateFormatter().date(from: until) else { return nil }
        let day = date.formatted(.dateTime.month(.abbreviated).day().year())
        switch status?.why {
        case .beta: return "Free for beta testers until \(day)"
        case .subscription: return "Through \(day)"
        default: return nil
        }
    }

    // MARK: - Asking the backend

    /// Starts listening for renewals and purchases made elsewhere. Once, at launch.
    func start() {
        guard listening == nil else { return }
        listening = Task { [weak self] in
            for await result in Transaction.updates {
                guard let self else { return }
                if case .verified(let transaction) = result {
                    await self.send([result.jwsRepresentation])
                    await transaction.finish()
                }
            }
        }
        Task { await sendCurrent() }
    }

    /// What this account gets today. Quietly keeps the last answer when offline.
    func refresh() async {
        guard let reply = await call("v1/tier", method: "GET", body: nil) else { return }
        save(reply)
    }

    func loadProducts() async {
        guard products.isEmpty else { return }
        productsMissing = false
        products = ((try? await Product.products(for: Self.productIds)) ?? [])
            .sorted { $0.price < $1.price }
        productsMissing = products.isEmpty
    }

    /// After `purchase(product)` in a view: tells the backend, then the purchase is done.
    func purchased(_ result: Product.PurchaseResult) async -> Bool {
        guard case .success(let verification) = result, case .verified(let transaction) = verification else { return false }
        await send([verification.jwsRepresentation])
        await transaction.finish()
        return true
    }

    /// "Restore purchases": asks Apple again, then sends what's current. A subscription
    /// bought while signed in to another wait. account moves to this one (M3). Says how it went.
    func restore() async -> String {
        try? await AppStore.sync()
        let signed = await currentTransactions()
        guard !signed.isEmpty else {
            await refresh()
            return "No wait. subscription on this Apple Account. If you paid with another one, sign in to it in iPhone Settings › your name › Media & Purchases, then try again."
        }
        guard let reply = await call("v1/subscription", method: "POST", body: ["transactions": Array(signed.prefix(10))],
                                     restore: true) else {
            return "Couldn't reach wait. to restore it. Try again in a bit."
        }
        save(reply)
        return hasPlus ? "Restored. You have wait. Plus on this account." : "Your subscription has ended, so there was nothing to restore."
    }

    private func currentTransactions() async -> [String] {
        var signed: [String] = []
        for await result in Transaction.currentEntitlements {
            if case .verified(let transaction) = result, transaction.productType == .autoRenewable {
                signed.append(result.jwsRepresentation)
            }
        }
        return signed
    }

    private func sendCurrent() async {
        let signed = await currentTransactions()
        if signed.isEmpty { await refresh() } else { await send(signed) }
    }

    private func send(_ transactions: [String]) async {
        guard !transactions.isEmpty else { return }
        guard let reply = await call("v1/subscription", method: "POST", body: ["transactions": Array(transactions.prefix(10))])
        else { return }
        save(reply)
    }

    private func save(_ data: Data) {
        guard let decoded = try? JSONDecoder().decode(Status.self, from: data) else { return }
        status = decoded
        defaults.set(data, forKey: Self.statusKey)
    }

    private struct SubscriptionBody: Encodable {
        let transactions: [String]
        let restore: Bool?
    }

    private func call(_ path: String, method: String, body: [String: [String]]?, restore: Bool = false) async -> Data? {
        guard let config = SyncService.shared.config else { return nil }
        var request = URLRequest(url: config.baseURL.appendingPathComponent(path))
        request.httpMethod = method
        request.timeoutInterval = 20
        request.setValue("Bearer \(config.token)", forHTTPHeaderField: "Authorization")
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try? JSONEncoder().encode(
                SubscriptionBody(transactions: body["transactions"] ?? [], restore: restore ? true : nil))
        }
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return data
    }

    /// Signing out: the next person asks again.
    func forget() {
        status = nil
        viewAs = nil
        defaults.removeObject(forKey: Self.statusKey)
    }
}
