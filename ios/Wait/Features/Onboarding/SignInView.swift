import AuthenticationServices
import SwiftUI

/// After the swipe-through: sign in with Apple, so your stuff is yours and backed up.
/// Shown whenever the build has a backend and this phone has no working key.
struct SignInView: View {
    @Environment(\.colorScheme) private var colorScheme
    @State private var nonce = Account.makeNonce()
    @State private var isWorking = false
    @State private var problem: String?

    var body: some View {
        VStack(spacing: 0) {
            Spacer()
            VStack(spacing: 14) {
                Text("wait.")
                    .font(.system(size: 52, weight: .bold, design: .rounded))
                    .foregroundStyle(Theme.text)
                Text("Sign in so your plans are yours, backed up, and there on a new phone.")
                    .font(.body)
                    .foregroundStyle(Theme.secondaryText)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 32)
            }
            Spacer()

            VStack(spacing: 12) {
                if let problem {
                    Text(problem)
                        .font(.footnote)
                        .foregroundStyle(Theme.error)
                        .multilineTextAlignment(.center)
                }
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
                Text(brand: "Only Apple's sign-in: no password, and wait. never sees your email.")
                    .font(.caption)
                    .foregroundStyle(Theme.secondaryText)
                    .multilineTextAlignment(.center)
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
                do {
                    try await Account.shared.signIn(with: credential, nonce: nonce)
                    Haptics.success()
                } catch let urlError as URLError {
                    problem = urlError.code == .notConnectedToInternet
                        ? "You're offline. Connect and try again."
                        : "Couldn't reach the backend. Try again?"
                } catch {
                    problem = error.localizedDescription
                }
                isWorking = false
            }
        }
    }
}
