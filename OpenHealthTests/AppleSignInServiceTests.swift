import Foundation
import Testing
@testable import OpenHealth

// MARK: - Fakes

@MainActor
private final class FakeApple: AppleAuthorizing {
    var credential = AppleCredential(
        userID: "apple-user",
        identityToken: "identity-token",
        authorizationCode: "auth-code",
        givenName: "Alex",
        familyName: "Morgan"
    )
    var isValid = true
    private(set) var hashedNonce: String?

    func authorize(hashedNonce: String) async throws -> AppleCredential {
        self.hashedNonce = hashedNonce
        return credential
    }

    func isCredentialValid(userID: String) async -> Bool { isValid }
}

private final class MemoryStore: SessionStore, @unchecked Sendable {
    var session: StoredSession?
    func load() -> StoredSession? { session }
    func save(_ session: StoredSession) throws { self.session = session }
    func clear() { session = nil }
}

/// Answers every request from `handler` and records what was sent.
private final class StubProtocol: URLProtocol {
    struct Sent: Sendable {
        var method: String
        var path: String
        var authorization: String?
        var body: [String: String]
    }

    nonisolated(unsafe) static var handler: (URLRequest) -> (Int, String) = { _ in (500, "") }
    nonisolated(unsafe) static var sent: [Sent] = []

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        var data = request.httpBody
        if data == nil, let stream = request.httpBodyStream {
            stream.open()
            var buffer = Data()
            var chunk = [UInt8](repeating: 0, count: 4096)
            while stream.hasBytesAvailable {
                let count = stream.read(&chunk, maxLength: chunk.count)
                if count <= 0 { break }
                buffer.append(chunk, count: count)
            }
            stream.close()
            data = buffer
        }
        let body = data.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: String] } ?? [:]
        Self.sent.append(Sent(
            method: request.httpMethod ?? "",
            path: request.url?.path(percentEncoded: false) ?? "",
            authorization: request.value(forHTTPHeaderField: "Authorization"),
            body: body
        ))
        let (status, json) = Self.handler(request)
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(json.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
}

private let userJSON = #"{"id": 1, "email": "a@privaterelay.appleid.com", "first_name": "Alex", "last_name": "Morgan", "date_joined": "2026-12-27T12:00:00Z"}"#

// MARK: - Tests

@Suite("Sign in with Apple", .serialized)
@MainActor
struct AppleSignInServiceTests {
    fileprivate let apple = FakeApple()
    fileprivate let store = MemoryStore()
    let service: AppleSignInService

    init() {
        StubProtocol.sent = []
        StubProtocol.handler = { _ in (500, "") }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubProtocol.self]
        let server = ServerClient(baseURL: URL(string: "http://server.test/")!, session: URLSession(configuration: configuration))
        service = AppleSignInService(server: server, store: store, apple: apple)
    }

    @Test func signInSendsTheIdentityTokenAndKeepsTheServerToken() async throws {
        StubProtocol.handler = { _ in (201, #"{"token": "api-token", "created": true, "user": \#(userJSON)}"#) }

        let account = try await service.signIn()

        #expect(account == Account(name: "Alex Morgan"))
        let sent = try #require(StubProtocol.sent.first)
        #expect(sent.method == "POST")
        #expect(sent.path == "/api/account/apple/sign-in/")
        #expect(sent.body["identity_token"] == "identity-token")
        #expect(sent.body["authorization_code"] == "auth-code")
        #expect(sent.body["first_name"] == "Alex")
        #expect(sent.body["last_name"] == "Morgan")
        // Apple gets the hash; the server gets the raw nonce and checks it against the token.
        let nonce = try #require(sent.body["nonce"])
        #expect(apple.hashedNonce == AppleSignInService.sha256(nonce))
        #expect(store.session == StoredSession(token: "api-token", appleUserID: "apple-user", name: "Alex Morgan"))
    }

    @Test func rejectedTokenFailsAndKeepsNothing() async {
        StubProtocol.handler = { _ in (401, #"{"detail": "Invalid Apple identity token"}"#) }
        await #expect(throws: ServerClient.Failure.unauthorized) { try await service.signIn() }
        #expect(store.session == nil)
    }

    @Test func restoreRefreshesTheName() async {
        store.session = StoredSession(token: "api-token", appleUserID: "apple-user", name: nil)
        StubProtocol.handler = { _ in (200, userJSON) }

        let account = await service.restoreSession()

        #expect(account == Account(name: "Alex Morgan"))
        #expect(StubProtocol.sent.first?.authorization == "Token api-token")
        #expect(store.session?.name == "Alex Morgan")
    }

    @Test func restoreStaysSignedInWhenOffline() async {
        store.session = StoredSession(token: "api-token", appleUserID: "apple-user", name: "Alex Morgan")
        StubProtocol.handler = { _ in (503, "") }
        #expect(await service.restoreSession() == Account(name: "Alex Morgan"))
    }

    @Test func restoreEndsWhenTheServerRefusesTheToken() async {
        store.session = StoredSession(token: "api-token", appleUserID: "apple-user", name: "Alex Morgan")
        StubProtocol.handler = { _ in (401, "") }
        #expect(await service.restoreSession() == nil)
        #expect(store.session == nil)
    }

    @Test func restoreEndsWhenAppleIDWasRevoked() async {
        store.session = StoredSession(token: "api-token", appleUserID: "apple-user", name: "Alex Morgan")
        apple.isValid = false
        #expect(await service.restoreSession() == nil)
        #expect(store.session == nil)
        #expect(StubProtocol.sent.isEmpty)
    }

    @Test func signOutTellsTheServerAndForgetsTheToken() async throws {
        StubProtocol.handler = { _ in (201, #"{"token": "api-token", "created": false, "user": \#(userJSON)}"#) }
        _ = try await service.signIn()
        StubProtocol.handler = { _ in (204, "") }

        await service.signOut()

        #expect(StubProtocol.sent.last?.path == "/api/account/sign-out/")
        #expect(StubProtocol.sent.last?.authorization == "Token api-token")
        #expect(store.session == nil)
    }

    @Test func deleteAccountKeepsTheSessionWhenTheServerFails() async throws {
        StubProtocol.handler = { _ in (201, #"{"token": "api-token", "created": false, "user": \#(userJSON)}"#) }
        _ = try await service.signIn()
        StubProtocol.handler = { _ in (500, "") }

        await #expect(throws: ServerClient.Failure.http(status: 500)) { try await service.deleteAccount() }
        #expect(store.session != nil)

        StubProtocol.handler = { _ in (204, "") }
        try await service.deleteAccount()
        #expect(StubProtocol.sent.last?.method == "DELETE")
        #expect(StubProtocol.sent.last?.path == "/api/account/me/")
        #expect(store.session == nil)
    }
}
