import AuthenticationServices
import CryptoKit
import Foundation
import Observation
import UIKit

/// Who's using the app. When the backend is built in (Config/Backend.xcconfig), everyone
/// signs in with Apple and the backend gives this phone its own key; their plans, lists
/// and AI limit are theirs alone. Without a built-in backend there are no accounts, and
/// the backup is set up by hand in Settings like before.
@MainActor
@Observable
final class Account {
    static let shared = Account(sync: .shared, store: .shared)

    private nonisolated static let accountKey = "accountId"
    private nonisolated static let ownerKey = "accountOwner"
    /// Who signed out on this phone last, so the same person signing back in keeps their setup.
    private nonisolated static let lastAccountKey = "account.lastSignedOut"

    /// The account this phone last signed in to. Kept when the key stops working, so
    /// signing back in to the same account keeps what's here.
    private(set) var accountId: String?
    /// The first account on the backend: sees test mode and the developer tools.
    private(set) var isOwner: Bool

    private let sync: SyncService
    private let store: ItemStore
    private let session: URLSession

    init(sync: SyncService, store: ItemStore, session: URLSession = .shared) {
        self.sync = sync
        self.store = store
        self.session = session
        accountId = Keychain.string(for: Self.accountKey)
        isOwner = Keychain.string(for: Self.ownerKey) == "1"
        store.personKey = ListItems.myKey(account: accountId)
    }

    /// Signed in on this phone (read by SyncService before it trusts a stored key).
    nonisolated static var hasAccount: Bool { Keychain.string(for: accountKey) != nil }

    /// Accounts are on: the build has a backend.
    var isRequired: Bool { sync.builtInHost != nil }

    /// Show the sign-in screen: accounts are on and there's no working key.
    var needsSignIn: Bool { isRequired && sync.config == nil }

    /// Test mode and the developer tools: always in builds run from Xcode, and on
    /// TestFlight or the App Store only for the owner.
    var showsTestTools: Bool {
        #if DEBUG
        return true
        #else
        return !isRequired || isOwner
        #endif
    }

    // MARK: - Signing in

    /// A fresh secret for one sign-in. Apple gets its SHA-256; the backend gets the
    /// secret itself and checks they match, so a token can't be reused.
    nonisolated static func makeNonce() -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        return bytes.map { String(format: "%02x", $0) }.joined()
    }

    nonisolated static func sha256(_ text: String) -> String {
        SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    enum SignInError: LocalizedError {
        case noBackend, noToken, refused, server(Int)

        var errorDescription: String? {
            switch self {
            case .noBackend: "This copy of wait. can't sign in. Get the latest one from TestFlight."
            case .noToken: "Apple didn't send what wait. needs. Try again?"
            case .refused: "wait. couldn't confirm that sign-in with Apple. Try again?"
            case .server: "Something went wrong on wait.'s side. Try again in a bit, or contact support."
            }
        }
    }

    private struct SignInResponse: Decodable {
        let token: String
        let accountId: String
        let isOwner: Bool?
    }

    /// After Apple says yes: trades Apple's token for this phone's own key.
    func signIn(with credential: ASAuthorizationAppleIDCredential, nonce: String) async throws {
        guard let host = sync.builtInHost else { throw SignInError.noBackend }
        guard let data = credential.identityToken, let identityToken = String(data: data, encoding: .utf8) else {
            throw SignInError.noToken
        }
        var request = URLRequest(url: host.appendingPathComponent("v1/auth/apple"))
        request.httpMethod = "POST"
        request.timeoutInterval = 20
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        var payload = ["identityToken": identityToken, "nonce": nonce]
        // Apple shares the name only the very first time: it becomes the name friends see.
        if let given = credential.fullName?.givenName, !given.isEmpty { payload["name"] = given }
        request.httpBody = try JSONEncoder().encode(payload)

        let (body, response) = try await session.data(for: request)
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard code == 200 else { throw code == 401 ? SignInError.refused : SignInError.server(code) }
        let result = try JSONDecoder().decode(SignInResponse.self, from: body)

        // Someone else's account was on this phone: their stuff doesn't come along.
        if let accountId, accountId != result.accountId {
            forgetThisPhone()
            SettingsBackup.shared.forget()
        }
        // Someone else signed out here before: their setup answers don't come along either.
        // The same person signing back in keeps theirs, so setup isn't asked again (S3).
        if let last = UserDefaults.standard.string(forKey: Self.lastAccountKey), last != result.accountId {
            SetupAnswers.reset()
            SettingsBackup.shared.forget()
        }
        // My settings from my account, before Home shows, so a new phone skips setup (S2).
        await SettingsBackup.shared.pull(host: host, token: result.token)
        UserDefaults.standard.removeObject(forKey: Self.lastAccountKey)
        accountId = result.accountId
        store.personKey = ListItems.myKey(account: result.accountId)
        isOwner = result.isOwner ?? false
        Keychain.set(result.accountId, for: Self.accountKey)
        Keychain.set(isOwner ? "1" : nil, for: Self.ownerKey)
        sync.signedIn(token: result.token)
        // Now that there's an account, friends' pushes can find this phone.
        UIApplication.shared.registerForRemoteNotifications()
        Task { await Membership.shared.refresh() }
    }

    // MARK: - Signing out

    /// Signs out and clears this phone. Everything stays in the account. What hasn't
    /// gone up yet goes first (Settings warns when it can't, S1). This phone stops
    /// getting friends' notifications (N5).
    func signOut() async {
        if sync.config != nil, store.hasPendingChanges { await sync.sync() }
        let body = Friends.lastPushToken.map { ["pushToken": $0] }
        _ = try? await send("v1/auth/signout", method: "POST", body: body)
        UIApplication.shared.unregisterForRemoteNotifications()
        if let accountId { UserDefaults.standard.set(accountId, forKey: Self.lastAccountKey) }
        endSession(keepSetup: true)
    }

    /// Changes on this phone that haven't reached the account yet, tried once more right now.
    /// True when some are still waiting (offline): signing out now would lose them.
    func hasUnsavedChanges() async -> Bool {
        guard store.hasPendingChanges else { return false }
        if sync.config != nil { await sync.sync() }
        return store.hasPendingChanges
    }

    /// Deletes the account and everything in it, on the backend and here. Apple's
    /// `authorizationCode` (from AppleReauth) lets the backend cancel Sign in with Apple too.
    func deleteAccount(authorizationCode: String?) async throws {
        let body = authorizationCode.map { ["authorizationCode": $0] }
        let code = try await send("v1/account", method: "DELETE", body: body)
        guard code == 200 else { throw SignInError.server(code) }
        endSession()
    }

    private func endSession(keepSetup: Bool = false) {
        forgetThisPhone(keepSetup: keepSetup)
        NotificationManager.shared.cancelAll()
        NotificationSends.forget()
        FriendOutbox.forget()
        accountId = nil
        store.personKey = ListItems.myKey(account: nil)
        isOwner = false
        Keychain.set(nil, for: Self.accountKey)
        Keychain.set(nil, for: Self.ownerKey)
        sync.signedOut()
        SharedPlans.shared.signedOut()
        Challenges.shared.signedOut()
        ActivityFeed.shared.signedOut()
    }

    /// Wipes this phone's copy (not the backup), so the next person starts clean.
    private func forgetThisPhone(keepSetup: Bool = false) {
        store.useTestMode(false)
        store.forgetLocalData()
        Task { await WakeUpCenter.shared.turnOffAll() }
        if !keepSetup { SetupAnswers.reset() }
        CalendarService.shared.reset()
        Friends.shared.forget()
        Pictures.shared.forgetAll()
        Membership.shared.forget()
        FreeTimeShare.shared.reset()
        WidgetPublisher.clear()
        WrapSettings.forget()
        Inbox.reset()
        InboxState.shared.reload()
    }

    private func send(_ path: String, method: String, body: [String: String]? = nil) async throws -> Int {
        guard let config = sync.config else { return 0 }
        var request = URLRequest(url: config.baseURL.appendingPathComponent(path))
        request.httpMethod = method
        request.timeoutInterval = 20
        request.setValue("Bearer \(config.token)", forHTTPHeaderField: "Authorization")
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONEncoder().encode(body)
        }
        let (_, response) = try await session.data(for: request)
        return (response as? HTTPURLResponse)?.statusCode ?? 0
    }
}

/// Right before deleting: asks Apple once more (Face ID or a tap), for a one-time code the
/// backend trades and cancels at once, so Sign in with Apple is disconnected too. Nothing
/// from Apple is stored. Cancelling throws `CancellationError`, and nothing is deleted.
@MainActor
final class AppleReauth: NSObject, ASAuthorizationControllerDelegate, ASAuthorizationControllerPresentationContextProviding {
    private var continuation: CheckedContinuation<String?, Error>?
    /// Kept alive while Apple's sheet is up.
    private static var current: AppleReauth?

    static func code() async throws -> String? {
        let reauth = AppleReauth()
        current = reauth
        defer { current = nil }
        return try await withCheckedThrowingContinuation { continuation in
            reauth.continuation = continuation
            let controller = ASAuthorizationController(authorizationRequests: [ASAuthorizationAppleIDProvider().createRequest()])
            controller.delegate = reauth
            controller.presentationContextProvider = reauth
            controller.performRequests()
        }
    }

    nonisolated func authorizationController(controller: ASAuthorizationController, didCompleteWithAuthorization authorization: ASAuthorization) {
        MainActor.assumeIsolated {
            let credential = authorization.credential as? ASAuthorizationAppleIDCredential
            let code = credential?.authorizationCode.flatMap { String(data: $0, encoding: .utf8) }
            continuation?.resume(returning: code)
            continuation = nil
        }
    }

    nonisolated func authorizationController(controller: ASAuthorizationController, didCompleteWithError error: Error) {
        MainActor.assumeIsolated {
            if (error as? ASAuthorizationError)?.code == .canceled {
                continuation?.resume(throwing: CancellationError())
            } else {
                // Apple couldn't answer: still delete; the backend just skips this step.
                continuation?.resume(returning: nil)
            }
            continuation = nil
        }
    }

    nonisolated func presentationAnchor(for controller: ASAuthorizationController) -> ASPresentationAnchor {
        MainActor.assumeIsolated {
            UIApplication.shared.connectedScenes
                .compactMap { ($0 as? UIWindowScene)?.keyWindow }
                .first ?? ASPresentationAnchor()
        }
    }
}
