import Foundation

/// Talks JSON to the Open Health server (`openhealth-server`). Auth is DRF's `Token <key>` header.
struct ServerClient: Sendable {
    enum Failure: Error, Equatable {
        /// `OpenHealthServerURL` is missing from Info.plist.
        case notConfigured
        /// The token was refused (HTTP 401). The session is over.
        case unauthorized
        case http(status: Int)
        case invalidResponse
    }

    let baseURL: URL?
    let session: URLSession

    init(baseURL: URL?, session: URLSession = .shared) {
        self.baseURL = baseURL
        self.session = session
    }

    /// The server from Info.plist (`OPENHEALTH_SERVER_URL` build setting).
    static func fromBundle(_ bundle: Bundle = .main) -> ServerClient {
        let value = (bundle.object(forInfoDictionaryKey: "OpenHealthServerURL") as? String)?
            .trimmingCharacters(in: .whitespaces) ?? ""
        return ServerClient(baseURL: value.isEmpty ? nil : URL(string: value))
    }

    static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return decoder
    }()

    static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase
        return encoder
    }()

    func send<Response: Decodable>(
        _ method: String,
        _ path: String,
        body: (some Encodable & Sendable)? = Optional<Empty>.none,
        token: String? = nil,
        as type: Response.Type = Response.self
    ) async throws -> Response {
        let data = try await sendRaw(method, path, body: body, token: token)
        return try Self.decoder.decode(Response.self, from: data)
    }

    @discardableResult
    func sendRaw(
        _ method: String,
        _ path: String,
        body: (some Encodable & Sendable)? = Optional<Empty>.none,
        token: String? = nil
    ) async throws -> Data {
        guard let baseURL else { throw Failure.notConfigured }
        var request = URLRequest(url: baseURL.appending(path: path))
        request.httpMethod = method
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let token { request.setValue("Token \(token)", forHTTPHeaderField: "Authorization") }
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try Self.encoder.encode(body)
        }
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw Failure.invalidResponse }
        switch http.statusCode {
        case 200..<300: return data
        case 401: throw Failure.unauthorized
        default: throw Failure.http(status: http.statusCode)
        }
    }

    struct Empty: Codable, Sendable {}
}

/// `UserSerializer` on the server.
struct ServerUser: Codable, Sendable, Equatable {
    var id: Int
    var email: String
    var firstName: String
    var lastName: String

    /// "First Last", or nil when Apple never shared a name.
    var name: String? {
        let name = [firstName, lastName]
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        return name.isEmpty ? nil : name
    }
}
