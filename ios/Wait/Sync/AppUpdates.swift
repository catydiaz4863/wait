import Foundation
import Observation
import StoreKit
import UIKit

/// "A new wait. is ready" (see UpdateNotice): asks the backend for the newest tester build
/// when the app opens, at most hourly. Sends only this build's number. With no connection
/// nothing shows, and it asks again next time.
@MainActor
@Observable
final class AppUpdates {
    static let shared = AppUpdates()

    /// This app's build ("13").
    let current = UpdateNotice.build(from: Bundle.main.infoDictionary ?? [:])
    private(set) var latest: Int?
    /// The TestFlight public link, when the owner set one on the backend.
    private(set) var link: String?
    private(set) var source: UpdateNotice.Source?
    /// The card is up.
    var showsCard = false

    private let defaults: UserDefaults
    private let session: URLSession
    @ObservationIgnored private var lastChecked: Date?

    private static let latestKey = "updates.latest"
    private static let linkKey = "updates.link"
    private static let dismissedKey = "updates.dismissed"

    init(defaults: UserDefaults = .standard, session: URLSession = .shared) {
        self.defaults = defaults
        self.session = session
        latest = defaults.object(forKey: Self.latestKey) as? Int
        link = defaults.string(forKey: Self.linkKey)
    }

    /// The newer build to tell them about (for the row in Settings), or nil.
    var newer: Int? {
        UpdateNotice.newer(current: current, latest: latest, source: source ?? .xcode)
    }

    private var dismissed: Int? { defaults.object(forKey: Self.dismissedKey) as? Int }

    /// Asks the backend (at most hourly), then pops the card up if it's new to them.
    /// `canShow`: nothing else is on screen (What's new, the chat, setting up).
    func check(canShow: Bool, now: Date = Date()) async {
        if source == nil { source = await Self.findSource() }
        guard source == .testFlight else { return }
        if UpdateNotice.shouldCheck(lastChecked: lastChecked, now: now) {
            lastChecked = now
            await ask()
        }
        if canShow, !showsCard,
           UpdateNotice.popsUp(current: current, latest: latest, source: .testFlight, dismissed: dismissed) {
            showsCard = true
        }
    }

    /// Closed any way (Update, Later, swiped down): not again for this build.
    func closed() {
        showsCard = false
        if let newer { defaults.set(newer, forKey: Self.dismissedKey) }
    }

    /// TestFlight, on wait.'s page when there's a link. Apple's TestFlight page if it isn't installed.
    func openTestFlight() {
        UIApplication.shared.open(UpdateNotice.testFlightURL(link: link)) { opened in
            if !opened { UIApplication.shared.open(UpdateNotice.testFlightWebPage) }
        }
    }

    private struct Answer: Decodable {
        let latest: Int?
        let link: String?
    }

    private func ask() async {
        guard let config = SyncService.shared.config else { return }
        var request = URLRequest(url: config.baseURL.appendingPathComponent("v1/app/build"))
        request.httpMethod = "POST"
        request.timeoutInterval = 15
        request.setValue("Bearer \(config.token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try? JSONSerialization.data(withJSONObject: ["build": current, "testFlight": true])
        guard let reply = try? await session.data(for: request),
              (reply.1 as? HTTPURLResponse)?.statusCode == 200,
              let answer = try? JSONDecoder().decode(Answer.self, from: reply.0) else { return }
        latest = answer.latest
        link = answer.link
        defaults.set(answer.latest, forKey: Self.latestKey)
        defaults.set(answer.link, forKey: Self.linkKey)
    }

    /// TestFlight, the App Store, or Xcode, from Apple's record of how the app was installed.
    private static func findSource() async -> UpdateNotice.Source {
        #if DEBUG
        return .xcode
        #else
        guard let result = try? await AppTransaction.shared else { return .appStore }
        switch result {
        case .verified(let transaction), .unverified(let transaction, _):
            switch transaction.environment {
            case .sandbox: return .testFlight
            case .xcode: return .xcode
            default: return .appStore
            }
        }
        #endif
    }

    // MARK: - The owner's notice for older builds (Settings › Developer)

    struct NoticeStatus: Decodable {
        let latest: Int?
        let sentFor: Int?
        let waiting: Int
        let canPush: Bool
    }

    func noticeStatus() async -> NoticeStatus? {
        guard let reply = try? await owner("v1/app/notice", method: "GET"), reply.1 == 200 else { return nil }
        return try? JSONDecoder().decode(NoticeStatus.self, from: reply.0)
    }

    enum NoticeResult: Equatable {
        case sent(Int), alreadySent, noPush, noBuild, failed
    }

    /// One push to phones on older builds. This phone's build counts as out from now on.
    func sendNotice() async -> NoticeResult {
        struct Sent: Decodable { let sent: Int?; let error: String? }
        // Only a TestFlight build counts as out: a build run from Xcode can be numbered ahead
        // of anything uploaded, and testers would be told to update to a build they can't get.
        if source == nil { source = await Self.findSource() }
        let body = source == .testFlight ? ["build": current] : nil
        guard let reply = try? await owner("v1/app/notice", method: "POST", body: body),
              let answer = try? JSONDecoder().decode(Sent.self, from: reply.0) else { return .failed }
        if reply.1 == 200, let sent = answer.sent { return .sent(sent) }
        switch answer.error {
        case "already_sent": return .alreadySent
        case "no_push": return .noPush
        case "no_build": return .noBuild
        default: return .failed
        }
    }

    private func owner(_ path: String, method: String, body: [String: Int]? = nil) async throws -> (Data, Int) {
        guard let config = SyncService.shared.config else { throw URLError(.userAuthenticationRequired) }
        var request = URLRequest(url: config.baseURL.appendingPathComponent(path))
        request.httpMethod = method
        request.timeoutInterval = 20
        request.setValue("Bearer \(config.token)", forHTTPHeaderField: "Authorization")
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        let (data, response) = try await session.data(for: request)
        return (data, (response as? HTTPURLResponse)?.statusCode ?? 0)
    }
}
