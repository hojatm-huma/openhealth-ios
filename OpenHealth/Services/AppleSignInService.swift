import AuthenticationServices
import CryptoKit
import Foundation
import UIKit

/// What Apple hands back after the person approves Sign in with Apple.
struct AppleCredential: Sendable, Equatable {
    var userID: String
    var identityToken: String
    var authorizationCode: String
    var givenName: String?
    var familyName: String?
}

/// The Apple side of sign-in. Split out so tests can stand in for Apple.
@MainActor
protocol AppleAuthorizing: AnyObject {
    /// Shows the Apple ID sheet. `hashedNonce` goes into the identity token.
    func authorize(hashedNonce: String) async throws -> AppleCredential
    /// Whether the Apple ID is still linked to the app (it can be revoked in Settings).
    func isCredentialValid(userID: String) async -> Bool
}

/// Real sign-in: Apple ID sheet, then the identity token goes to `POST /api/account/apple/sign-in/`
/// and the server's API token is kept in the Keychain.
@MainActor
final class AppleSignInService: SignInService {
    enum Failure: Error {
        case missingCredential
    }

    private let server: ServerClient
    private let store: SessionStore
    private let apple: AppleAuthorizing
    private(set) var session: StoredSession?

    init(
        server: ServerClient = .fromBundle(),
        store: SessionStore = KeychainSessionStore(),
        apple: AppleAuthorizing = AppleIDAuthorizer()
    ) {
        self.server = server
        self.store = store
        self.apple = apple
    }

    /// The API token for other server calls, such as making widgets.
    var token: String? { session?.token }

    func restoreSession() async -> Account? {
        guard let stored = store.load() else { return nil }
        guard await apple.isCredentialValid(userID: stored.appleUserID) else {
            end()
            return nil
        }
        session = stored
        do {
            let user: ServerUser = try await server.send("GET", "api/account/me/", token: stored.token)
            update(name: user.name)
        } catch ServerClient.Failure.unauthorized {
            end()
            return nil
        } catch {
            // Offline or the server is down: stay signed in with what we remember.
        }
        return session.map { Account(name: $0.name) }
    }

    func signIn() async throws -> Account {
        let nonce = Self.makeNonce()
        let credential = try await apple.authorize(hashedNonce: Self.sha256(nonce))
        let response: SignInResponse = try await server.send(
            "POST",
            "api/account/apple/sign-in/",
            body: SignInRequest(
                identityToken: credential.identityToken,
                authorizationCode: credential.authorizationCode,
                nonce: nonce,
                firstName: credential.givenName ?? "",
                lastName: credential.familyName ?? ""
            )
        )
        let session = StoredSession(
            token: response.token,
            appleUserID: credential.userID,
            name: response.user.name
        )
        try store.save(session)
        self.session = session
        return Account(name: session.name)
    }

    func signOut() async {
        if let token {
            // Best effort: the local session ends either way.
            _ = try? await server.sendRaw("POST", "api/account/sign-out/", token: token)
        }
        end()
    }

    func deleteAccount() async throws {
        guard let token else { return end() }
        do {
            try await server.sendRaw("DELETE", "api/account/me/", token: token)
        } catch ServerClient.Failure.unauthorized {
            // The server no longer knows this token, so there's nothing left to delete.
        }
        end()
    }

    private func update(name: String?) {
        guard var session, session.name != name else { return }
        session.name = name
        self.session = session
        try? store.save(session)
    }

    private func end() {
        session = nil
        store.clear()
    }

    // MARK: Nonce

    /// A random string sent to the server as is and to Apple as its SHA-256, so a stolen
    /// identity token can't be replayed.
    nonisolated static func makeNonce() -> String {
        var generator = SystemRandomNumberGenerator()
        let bytes = (0..<32).map { _ in UInt8.random(in: .min ... .max, using: &generator) }
        return Data(bytes).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    nonisolated static func sha256(_ text: String) -> String {
        SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    // MARK: Wire types

    struct SignInRequest: Encodable, Sendable {
        var identityToken: String
        var authorizationCode: String
        var nonce: String
        var firstName: String
        var lastName: String
    }

    struct SignInResponse: Decodable, Sendable {
        var token: String
        var created: Bool
        var user: ServerUser
    }
}

// MARK: - Apple ID sheet

/// Runs `ASAuthorizationController` for an Apple ID and turns its delegate calls into `async`.
@MainActor
final class AppleIDAuthorizer: NSObject, AppleAuthorizing {
    private var continuation: CheckedContinuation<AppleCredential, Error>?
    private var controller: ASAuthorizationController?

    func authorize(hashedNonce: String) async throws -> AppleCredential {
        // Only one sheet at a time: a new request ends any earlier one that never finished.
        if let continuation {
            continuation.resume(throwing: CancellationError())
            self.continuation = nil
        }
        let request = ASAuthorizationAppleIDProvider().createRequest()
        request.requestedScopes = [.fullName, .email]
        request.nonce = hashedNonce

        let controller = ASAuthorizationController(authorizationRequests: [request])
        controller.delegate = self
        controller.presentationContextProvider = self
        self.controller = controller
        return try await withCheckedThrowingContinuation { continuation in
            self.continuation = continuation
            controller.performRequests()
        }
    }

    func isCredentialValid(userID: String) async -> Bool {
        let state = try? await ASAuthorizationAppleIDProvider().credentialState(forUserID: userID)
        // `.transferred` happens when the app moves between teams; the server still knows the user.
        // Unknown (nil) means we couldn't ask, so don't sign the person out for it.
        return state.map { $0 == .authorized || $0 == .transferred } ?? true
    }

    private func finish(_ result: Result<AppleCredential, Error>) {
        continuation?.resume(with: result)
        continuation = nil
        controller = nil
    }

    private nonisolated static func credential(from authorization: ASAuthorization) -> AppleCredential? {
        guard let apple = authorization.credential as? ASAuthorizationAppleIDCredential,
              let token = apple.identityToken.flatMap({ String(data: $0, encoding: .utf8) }) else { return nil }
        return AppleCredential(
            userID: apple.user,
            identityToken: token,
            authorizationCode: apple.authorizationCode.flatMap { String(data: $0, encoding: .utf8) } ?? "",
            givenName: apple.fullName?.givenName,
            familyName: apple.fullName?.familyName
        )
    }
}

extension AppleIDAuthorizer: ASAuthorizationControllerDelegate {
    nonisolated func authorizationController(
        controller: ASAuthorizationController,
        didCompleteWithAuthorization authorization: ASAuthorization
    ) {
        let credential = Self.credential(from: authorization)
        MainActor.assumeIsolated {
            finish(credential.map { .success($0) } ?? .failure(AppleSignInService.Failure.missingCredential))
        }
    }

    nonisolated func authorizationController(controller: ASAuthorizationController, didCompleteWithError error: Error) {
        let error = error as NSError
        MainActor.assumeIsolated {
            finish(.failure(error))
        }
    }
}

extension AppleIDAuthorizer: ASAuthorizationControllerPresentationContextProviding {
    nonisolated func presentationAnchor(for controller: ASAuthorizationController) -> ASPresentationAnchor {
        MainActor.assumeIsolated {
            let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            let scene = scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
            return scene?.keyWindow ?? scene?.windows.first ?? ASPresentationAnchor()
        }
    }
}
