import Foundation

struct GitHubError: LocalizedError {
    let errorDescription: String?
    /// True if nothing can be read at all, false if only one request failed.
    let affectsEverything: Bool

    init(_ message: String, affectsEverything: Bool = false) {
        errorDescription = message
        self.affectsEverything = affectsEverything
    }
}

/// Read-only access to GitHub. The tests provide their own implementation.
protocol GitHubAPI: Sendable {
    var isNearRateLimit: Bool { get async }
    func get<Value: Decodable & Sendable>(_ path: String) async throws -> Value
    func dropCache(under path: String) async
}

/// Reads GitHub's REST API with the token of the GitHub CLI. It only ever sends GET requests.
///
/// Responses are cached by ETag, because a "304 Not Modified" does not count against the rate limit.
actor GitHub: GitHubAPI {
    /// The limit is shared with everything else that uses the same token, so some of it is left free.
    private static let reservedRequests = 800

    private struct CachedResponse {
        let etag: String
        let value: any Sendable
    }

    private var token: String?
    private var cache: [String: CachedResponse] = [:]
    private var remainingRequests = Int.max
    private var rateLimitReset = Date.distantPast
    /// Nothing is sent before this, because GitHub asked to wait.
    private var pausedUntil = Date.distantPast
    private let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 20
        configuration.urlCache = nil
        return URLSession(configuration: configuration)
    }()

    var isNearRateLimit: Bool { rateLimitReset > .now && remainingRequests < Self.reservedRequests }

    func get<Value: Decodable & Sendable>(_ path: String) async throws -> Value {
        guard pausedUntil <= .now else { throw pauseError }
        let cached = cache[path]
        let request = try makeRequest(path, etag: cached?.etag)

        guard let (data, urlResponse) = try? await session.data(for: request),
              let response = urlResponse as? HTTPURLResponse
        else {
            throw GitHubError("GitHub can’t be reached.", affectsEverything: true)
        }
        updateRateLimit(from: response)

        if response.statusCode == 304, let value = cached?.value as? Value { return value }
        guard response.statusCode == 200 else { throw error(for: response) }

        let value = try JSONDecoder.github.decode(Value.self, from: data)
        if let etag = response.value(forHTTPHeaderField: "ETag") {
            cache[path] = CachedResponse(etag: etag, value: value)
        }
        return value
    }

    func dropCache(under path: String) {
        cache = cache.filter { !$0.key.hasPrefix(path) }
    }

    private func makeRequest(_ path: String, etag: String?) throws -> URLRequest {
        let token = try token ?? Self.readToken()
        self.token = token

        var request = URLRequest(url: URL(string: "https://api.github.com\(path)")!)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("pawproval", forHTTPHeaderField: "User-Agent")
        request.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
        request.setValue(etag, forHTTPHeaderField: "If-None-Match")
        return request
    }

    private func updateRateLimit(from response: HTTPURLResponse) {
        guard let remaining = response.value(forHTTPHeaderField: "x-ratelimit-remaining").flatMap(Int.init) else { return }
        let reset = response.value(forHTTPHeaderField: "x-ratelimit-reset").flatMap(TimeInterval.init)
        remainingRequests = remaining
        rateLimitReset = Date(timeIntervalSince1970: reset ?? 0)
    }

    private var pauseError: GitHubError {
        let time = pausedUntil.formatted(date: .omitted, time: .shortened)
        return GitHubError("GitHub’s rate limit is used up. Pawproval tries again at \(time).", affectsEverything: true)
    }

    private func error(for response: HTTPURLResponse) -> GitHubError {
        let statusCode = response.statusCode
        if statusCode == 401 {
            // Asks gh again next time, in case the user has signed in since.
            token = nil
            return GitHubError("GitHub rejected your login. Run “gh auth login”.", affectsEverything: true)
        }
        if let end = pauseEnd(
            statusCode: statusCode, retryAfter: response.value(forHTTPHeaderField: "Retry-After"),
            hasRequestsLeft: remainingRequests > 0, rateLimitReset: rateLimitReset, now: .now) {
            pausedUntil = end
            return pauseError
        }
        return GitHubError("GitHub answered with status \(statusCode).")
    }

    private static func readToken() throws -> String {
        guard let token = try Shell.run(Shell.ghPath(), "auth", "token", "--hostname", "github.com"), !token.isEmpty else {
            throw GitHubError("You’re not signed in to the GitHub CLI. Run “gh auth login”.", affectsEverything: true)
        }
        return token
    }
}

/// Returns until when to send nothing, or nil if the response has nothing to do with a rate limit.
func pauseEnd(statusCode: Int, retryAfter: String?, hasRequestsLeft: Bool, rateLimitReset: Date, now: Date) -> Date? {
    guard statusCode == 403 || statusCode == 429 else { return nil }
    if let seconds = retryAfter.flatMap(TimeInterval.init) { return now + seconds }
    if !hasRequestsLeft { return max(rateLimitReset, now + 60) }
    return statusCode == 429 ? now + 60 : nil
}

extension JSONDecoder {
    static var github: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}
