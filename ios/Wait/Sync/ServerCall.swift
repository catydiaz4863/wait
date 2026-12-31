import Foundation

/// One request to wait.'s own server with this phone's key, for the small pages that only
/// need an answer (what deleting loses, settings, support messages). Nil when signed out.
@MainActor
enum ServerCall {
    struct Failed: Error { let status: Int }

    /// The body and the status code, or nil when this phone isn't signed in.
    static func send(_ path: String, method: String = "GET", body: Data? = nil,
                     timeout: TimeInterval = 20) async throws -> (data: Data, status: Int)? {
        guard let config = SyncService.shared.config else { return nil }
        var request = URLRequest(url: config.baseURL.appendingPathComponent(path))
        request.httpMethod = method
        request.timeoutInterval = timeout
        request.setValue("Bearer \(config.token)", forHTTPHeaderField: "Authorization")
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = body
        }
        let (data, response) = try await URLSession.shared.data(for: request)
        return (data, (response as? HTTPURLResponse)?.statusCode ?? 0)
    }

    /// GET a JSON answer. Throws when it isn't a 200 or doesn't read.
    static func get<T: Decodable>(_ path: String, as type: T.Type) async throws -> T? {
        guard let reply = try await send(path) else { return nil }
        guard reply.status == 200 else { throw Failed(status: reply.status) }
        return try JSONDecoder().decode(T.self, from: reply.data)
    }

    /// POST or PUT some JSON; the status code back (0 when signed out).
    @discardableResult
    static func post(_ path: String, method: String = "POST", json: some Encodable) async throws -> Int {
        try await send(path, method: method, body: try JSONEncoder().encode(json))?.status ?? 0
    }
}
