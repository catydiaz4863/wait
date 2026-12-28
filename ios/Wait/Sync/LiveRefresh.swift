import Foundation

/// Keeps friends' changes coming in while the app is open: what they change, invites and
/// friend requests show up within ~20 seconds, without closing the app. Push notifications
/// do the same instantly when they're set up; this is the fallback, and only runs while
/// the app is on screen.
@MainActor
enum LiveRefresh {
    /// How often to look while the app is open.
    static let interval: Duration = .seconds(20)

    /// Sync and reload friends now (pull to refresh, a push, coming back to the app).
    static func now() async {
        await SyncService.shared.sync()
        await Friends.shared.load()
        await SharedPlans.shared.load()
        await Challenges.shared.load()
        await ActivityFeed.shared.load()
        await Membership.shared.refresh()
    }

    /// Runs while the app is open. Only looks when there's someone to hear from: friends,
    /// requests either way, or something shared. Friend requests still come in through
    /// pushes and every time the app comes back.
    static func whileOpen() async {
        while !Task.isCancelled {
            try? await Task.sleep(for: interval)
            guard !Task.isCancelled else { return }
            let friends = Friends.shared
            guard friends.isAvailable else { continue }
            if !friends.friends.isEmpty || !ItemStore.shared.shares.isEmpty {
                await SyncService.shared.sync()
            }
            await friends.load()
            // Votes and RSVPs on plans I'm on (a new plan comes with a push, or on coming back).
            if !SharedPlans.shared.plans.isEmpty { await SharedPlans.shared.load() }
            // Friends' check-ins on challenges I'm in.
            if !Challenges.shared.running.isEmpty { await Challenges.shared.load() }
        }
    }
}
