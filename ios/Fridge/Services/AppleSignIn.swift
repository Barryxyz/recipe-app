import AuthenticationServices
import CryptoKit
import Foundation
import Observation
import Supabase
import UIKit

/// F0.2 v1: Sign in with Apple.
///
/// - **Link:** attaches the Apple ID to the current (anonymous) account, so the user id and all
///   data stay the same, and the account can be signed back into after a reinstall or on a new phone.
/// - **Switch:** that Apple ID already has an account (a reinstall): sign in to it. The account
///   this phone was using is deleted, after a confirmation that says so.
/// - **Sign out:** only for linked accounts. A new anonymous account starts (SessionStore).
@MainActor
@Observable
final class AppleAccount {
    static let shared = AppleAccount()

    private(set) var isLinked = false
    private(set) var email: String?

    /// Asks the server: the session saved on the phone can predate the link.
    func refresh() async {
        let user = supabase.auth.currentSession == nil ? nil
            : ((try? await supabase.auth.user()) ?? supabase.auth.currentUser)
        isLinked = user.map(Self.isSignedIn) ?? false
        email = isLinked ? user?.email.flatMap { $0.isEmpty ? nil : $0 } : nil
    }

    /// Linked to Apple, or no longer anonymous (a saved session can lack the identities list).
    nonisolated static func isSignedIn(_ user: User) -> Bool {
        (user.identities?.contains { $0.provider == "apple" } ?? false) || !user.isAnonymous
    }

    enum LinkOutcome {
        case linked
        /// The Apple ID belongs to another account; `switchTo` signs in to it.
        case belongsToAnotherAccount(AppleCredential)
    }

    func link(_ c: AppleCredential) async throws -> LinkOutcome {
        // Already signed in (the button showed by mistake): nothing to link or switch.
        if let user = try? await supabase.auth.user(), Self.isSignedIn(user) {
            await refresh()
            return .linked
        }
        do {
            _ = try await supabase.auth.linkIdentityWithIdToken(credentials: c.openID)
            await refresh()
            Events.log(.appleLinked)
            return .linked
        } catch let error as AuthError where error.errorCode == .identityAlreadyExists {
            return .belongsToAnotherAccount(c)
        }
    }

    /// Signs in to the account that owns this Apple ID, then deletes the one this phone was
    /// using, only if that was a different, anonymous account. Signing in comes first, so a
    /// failure leaves everything as it was. The server also refuses to delete a non-anonymous
    /// account this way (`delete_replaced_anonymous_account`).
    func switchTo(_ c: AppleCredential) async throws {
        let previous = supabase.auth.currentSession
        let session = try await supabase.auth.signInWithIdToken(credentials: c.openID)
        if let previous, Self.shouldDeleteReplaced(previous: previous.user, now: session.user) {
            await Self.deleteReplacedAccount(accessToken: previous.accessToken)
        }
        AccountDeletion.clearLocalData(keepDeviceSettings: true)
        await refresh()
        Events.log(.appleSwitched)
    }

    func signOut() async throws {
        try await supabase.auth.signOut()
        AccountDeletion.clearLocalData(keepDeviceSettings: true)
        await refresh()
    }

    nonisolated static func shouldDeleteReplaced(previous: User, now: User) -> Bool {
        previous.id != now.id && previous.isAnonymous && !isSignedIn(previous)
    }

    /// Deletes the replaced anonymous account with its own (still valid) token. Best effort: if
    /// it fails, that account is left unused rather than blocking the switch.
    private static func deleteReplacedAccount(accessToken: String) async {
        var request = URLRequest(url: AppConfig.supabaseURL.appendingPathComponent("rest/v1/rpc/delete_replaced_anonymous_account"))
        request.httpMethod = "POST"
        request.setValue(AppConfig.supabaseKey, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        request.setValue("app", forHTTPHeaderField: "Content-Profile")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = Data("{}".utf8)
        _ = try? await URLSession.shared.data(for: request)
    }
}

/// What a Sign in with Apple returns, with the nonce Supabase checks against the ID token.
struct AppleCredential {
    let idToken: String
    let nonce: String
    let authorizationCode: String?

    var openID: OpenIDConnectCredentials { .init(provider: .apple, idToken: idToken, nonce: nonce) }
}

enum AppleSignIn {
    /// A random nonce. Apple gets its SHA-256 (`hashed`); Supabase gets the raw value.
    static func newNonce() -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        return Data(bytes).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    static func hashed(_ nonce: String) -> String {
        SHA256.hash(data: Data(nonce.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    /// No name or email is requested: the account doesn't need them.
    static func configure(_ request: ASAuthorizationAppleIDRequest, nonce: String) {
        request.requestedScopes = []
        request.nonce = hashed(nonce)
    }

    static func credential(from authorization: ASAuthorization, nonce: String) throws -> AppleCredential {
        guard let apple = authorization.credential as? ASAuthorizationAppleIDCredential,
              let tokenData = apple.identityToken, let idToken = String(data: tokenData, encoding: .utf8)
        else { throw AppleSignInError.noToken }
        return AppleCredential(idToken: idToken, nonce: nonce,
                               authorizationCode: apple.authorizationCode.flatMap { String(data: $0, encoding: .utf8) })
    }

    static func isCancel(_ error: Error) -> Bool {
        (error as? ASAuthorizationError)?.code == .canceled
    }

    /// Asks Apple again without the button: used to get a fresh code before Delete account.
    static func reauthorize() async throws -> AppleCredential {
        let nonce = newNonce()
        let request = ASAuthorizationAppleIDProvider().createRequest()
        configure(request, nonce: nonce)
        let authorization = try await AppleAuthorizer().perform(request)
        return try credential(from: authorization, nonce: nonce)
    }
}

enum AppleSignInError: LocalizedError {
    case noToken
    var errorDescription: String? { "Apple didn't return a sign-in token. Try again." }
}

/// ASAuthorizationController as one async call.
@MainActor
private final class AppleAuthorizer: NSObject, ASAuthorizationControllerDelegate,
    ASAuthorizationControllerPresentationContextProviding {
    private var continuation: CheckedContinuation<ASAuthorization, Error>?
    private var keepAlive: AppleAuthorizer?

    func perform(_ request: ASAuthorizationRequest) async throws -> ASAuthorization {
        try await withCheckedThrowingContinuation { continuation in
            self.continuation = continuation
            keepAlive = self
            let controller = ASAuthorizationController(authorizationRequests: [request])
            controller.delegate = self
            controller.presentationContextProvider = self
            controller.performRequests()
        }
    }

    nonisolated func authorizationController(controller: ASAuthorizationController,
                                             didCompleteWithAuthorization authorization: ASAuthorization) {
        MainActor.assumeIsolated { finish(.success(authorization)) }
    }

    nonisolated func authorizationController(controller: ASAuthorizationController, didCompleteWithError error: Error) {
        MainActor.assumeIsolated { finish(.failure(error)) }
    }

    nonisolated func presentationAnchor(for controller: ASAuthorizationController) -> ASPresentationAnchor {
        MainActor.assumeIsolated {
            UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
                .flatMap(\.windows).first(where: \.isKeyWindow) ?? ASPresentationAnchor()
        }
    }

    private func finish(_ result: Result<ASAuthorization, Error>) {
        continuation?.resume(with: result)
        continuation = nil
        keepAlive = nil
    }
}
