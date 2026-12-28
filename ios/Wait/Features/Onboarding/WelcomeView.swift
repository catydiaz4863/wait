import AuthenticationServices
import SwiftUI

/// The first screen: what wait. does in one short chat that plays by itself, then
/// "Continue with Apple". Replaces the old 8-card swipe-through and the separate
/// sign-in screen. Also shown when a signed-out phone needs to sign in again.
struct WelcomeView: View {
    /// Seen once, or set up before this screen existed: never shown again (unless signed out).
    static let seenKey = "onboardingSeen"

    /// Builds with a backend and no working key: the button signs in with Apple.
    /// Otherwise it's just "Get started".
    let signsIn: Bool

    @AppStorage(WelcomeView.seenKey) private var seen = false
    @Environment(\.colorScheme) private var colorScheme
    @State private var nonce = Account.makeNonce()
    @State private var isWorking = false
    @State private var problem: String?

    var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 12)
            VStack(spacing: 6) {
                Text("wait.")
                    .font(.system(size: 68, weight: .bold))
                    .foregroundStyle(Theme.primary)
                Text("For people who don't plan.")
                    .font(.title3)
                    .foregroundStyle(Theme.text)
            }
            Spacer(minLength: 20)
            WelcomeChat()
                .padding(.horizontal, 24)
            Spacer(minLength: 20)

            VStack(spacing: 12) {
                if let problem {
                    Text(problem)
                        .font(.footnote)
                        .foregroundStyle(Theme.error)
                        .multilineTextAlignment(.center)
                    if let support = SupportLink.url {
                        Link("Contact support", destination: support)
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(Theme.primary)
                    }
                }
                if signsIn {
                    ZStack {
                        SignInWithAppleButton(.continue) { request in
                            problem = nil
                            nonce = Account.makeNonce()
                            request.requestedScopes = []  // wait. doesn't need your name or email
                            request.nonce = Account.sha256(nonce)
                        } onCompletion: { result in
                            handle(result)
                        }
                        .signInWithAppleButtonStyle(colorScheme == .dark ? .white : .black)
                        .frame(height: 52)
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .opacity(isWorking ? 0.3 : 1)
                        .disabled(isWorking)
                        if isWorking { ProgressView() }
                    }
                    Text(brand: "No password. wait. never sees your email.")
                        .font(.caption)
                        .foregroundStyle(Theme.secondaryText)
                        .multilineTextAlignment(.center)
                } else {
                    Button {
                        Haptics.success()
                        seen = true
                    } label: {
                        Text("Get started")
                            .font(.body.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 15)
                            .background(Theme.primary, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                            .foregroundStyle(Theme.onPrimary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 24)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.background.ignoresSafeArea())
    }

    private func handle(_ result: Result<ASAuthorization, Error>) {
        switch result {
        case .failure(let error):
            // Closing Apple's sheet isn't a problem worth a red message.
            if (error as? ASAuthorizationError)?.code != .canceled {
                problem = "Apple sign-in didn't work. Try again?"
            }
        case .success(let authorization):
            guard let credential = authorization.credential as? ASAuthorizationAppleIDCredential else {
                problem = "Apple sign-in didn't work. Try again?"
                return
            }
            isWorking = true
            let nonce = nonce
            Task {
                // Before signing in finishes, so "Get started" never flashes up after it.
                seen = true
                do {
                    try await Account.shared.signIn(with: credential, nonce: nonce)
                    Haptics.success()
                } catch let urlError as URLError {
                    problem = urlError.code == .notConnectedToInternet
                        ? "You're offline. Connect and try again."
                        : "wait. couldn't be reached. Try again in a bit."
                } catch {
                    problem = error.localizedDescription
                }
                isWorking = false
            }
        }
    }
}

/// One message, one answer, three things it made: plays once, a beat at a time
/// (all at once for Reduce Motion).
private struct WelcomeChat: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            bubble("dentist friday at 3, need eggs, and I want to read more", fromMe: true)
                .opacity(shown >= 1 ? 1 : 0)
                .offset(y: shown >= 1 ? 0 : 14)
            VStack(alignment: .leading, spacing: 6) {
                line("🦷", "Dentist", "Fri 3 PM")
                line("🥚", "Eggs", "Groceries")
                line("📖", "Read", "a habit, 3× a week")
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .opacity(shown >= 2 ? 1 : 0)
            .offset(y: shown >= 2 ? 0 : 14)
            HStack(spacing: 8) {
                ForEach(["📅 Plans", "🛒 Lists", "🏋️ Habits"], id: \.self) { word in
                    Text(word)
                        .font(.footnote.weight(.semibold))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(Theme.primarySoft, in: Capsule())
                        .foregroundStyle(Theme.onPrimarySoft)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 4)
            .opacity(shown >= 3 ? 1 : 0)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Example: you say dentist friday at 3, need eggs, and I want to read more. wait. adds the dentist on Friday at 3, eggs to Groceries, and Read as a habit.")
        .task {
            if reduceMotion {
                shown = 3
                return
            }
            for step in 1...3 {
                try? await Task.sleep(for: .milliseconds(step == 1 ? 400 : 900))
                withAnimation(.spring(duration: 0.5)) { shown = step }
            }
        }
    }

    private func bubble(_ text: String, fromMe: Bool) -> some View {
        HStack {
            if fromMe { Spacer(minLength: 40) }
            Text(text)
                .font(.subheadline)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(fromMe ? Theme.primary : Theme.surface,
                            in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .foregroundStyle(fromMe ? Theme.onPrimary : Theme.text)
            if !fromMe { Spacer(minLength: 40) }
        }
    }

    private func line(_ emoji: String, _ title: String, _ detail: String) -> some View {
        (Text("\(emoji) ") + Text(title).bold() + Text(" · \(detail)").foregroundStyle(Theme.secondaryText))
            .font(.subheadline)
            .foregroundStyle(Theme.text)
    }
}
