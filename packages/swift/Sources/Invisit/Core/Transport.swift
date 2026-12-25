import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

struct HTTPRequest: Sendable {
    var url: URL
    var method: String
    var headers: [String: String]
    var body: Data?
}

struct HTTPResponse: Sendable {
    var status: Int
    /* Lowercased names. */
    var headers: [String: String]
    var body: Data
}

/* The one thing the SDK asks of the network; a fake in tests. */
protocol HTTPClient: Sendable {
    func send(_ request: HTTPRequest) async throws -> HTTPResponse
}

struct URLSessionHTTPClient: HTTPClient {
    let session: URLSession

    init() {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 15
        configuration.httpCookieStorage = nil
        configuration.urlCache = nil
        session = URLSession(configuration: configuration)
    }

    func send(_ request: HTTPRequest) async throws -> HTTPResponse {
        var urlRequest = URLRequest(url: request.url)
        urlRequest.httpMethod = request.method
        urlRequest.httpBody = request.body
        for (name, value) in request.headers { urlRequest.setValue(value, forHTTPHeaderField: name) }
        let (data, response) = try await session.data(for: urlRequest)
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        var headers: [String: String] = [:]
        for (name, value) in http.allHeaderFields {
            if let name = name as? String, let value = value as? String { headers[name.lowercased()] = value }
        }
        return HTTPResponse(status: http.statusCode, headers: headers, body: data)
    }
}

struct Rejection: Sendable, Decodable {
    let eventId: String?
    let reason: String
    let message: String?
    enum CodingKeys: String, CodingKey { case reason, message, eventId = "event_id" }
}

enum SendOutcome: Sendable {
    /* Every event was answered: accepted, a duplicate, or refused for good. */
    case answered(rejected: [Rejection])
    /* The batch is too large: send fewer at once. */
    case tooLarge
    /* The envelope itself was refused: it never will be accepted. */
    case refused(status: Int)
    /* The key is wrong or revoked: nothing more is sent until the next launch. */
    case unauthorized
    case retry(after: TimeInterval?, reason: String)
}

struct Endpoint: Sendable {
    let host: URL
    let key: String
    let http: any HTTPClient

    func url(_ path: String) -> URL {
        host.appendingPathComponent(path)
    }
}

enum Transport {
    static func send(_ batch: Batch, sentAt: Date, to endpoint: Endpoint) async -> SendOutcome {
        let body: Data
        do {
            body = try JSON.encode(
                BatchBody(sentAt: Timestamp.iso(sentAt), context: batch.context, dropped: batch.dropped, events: batch.events))
        } catch {
            return .refused(status: 0)
        }
        let request = HTTPRequest(
            url: endpoint.url("v1/app/events"),
            method: "POST",
            headers: ["Authorization": "Bearer \(endpoint.key)", "Content-Type": "application/json"],
            body: body)
        do {
            return outcome(of: try await endpoint.http.send(request), now: sentAt)
        } catch {
            return .retry(after: nil, reason: error.localizedDescription)
        }
    }

    static func outcome(of response: HTTPResponse, now: Date) -> SendOutcome {
        switch response.status {
        case 200..<300:
            struct Answer: Decodable { let rejected: [Rejection]? }
            let answer = try? JSON.decode(Answer.self, from: response.body)
            return .answered(rejected: answer?.rejected ?? [])
        case 413: return .tooLarge
        case 401, 403: return .unauthorized
        case 408, 429, 500...:
            return .retry(after: retryAfter(response.headers["retry-after"], now: now), reason: "HTTP \(response.status)")
        default: return .refused(status: response.status)
        }
    }

    /* Seconds, or an HTTP date. */
    static func retryAfter(_ header: String?, now: Date) -> TimeInterval? {
        guard let header = header?.trimmingCharacters(in: .whitespaces), !header.isEmpty else { return nil }
        if let seconds = Double(header), seconds.isFinite { return max(0, seconds) }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "GMT")
        formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
        return formatter.date(from: header).map { max(0, $0.timeIntervalSince(now)) }
    }

    /* The config as it stands, or nil when it cannot be read: the caller keeps the last one. */
    static func fetchConfig(_ endpoint: Endpoint, cached: CachedConfig?) async -> CachedConfig? {
        var headers = ["Authorization": "Bearer \(endpoint.key)"]
        if let etag = cached?.etag { headers["If-None-Match"] = etag }
        let request = HTTPRequest(url: endpoint.url("v1/app/config"), method: "GET", headers: headers, body: nil)
        guard let response = try? await endpoint.http.send(request) else { return nil }
        if response.status == 304 { return cached }
        guard (200..<300).contains(response.status),
              let config = try? JSON.decode(RemoteConfig.self, from: response.body) else { return nil }
        return CachedConfig(etag: response.headers["etag"], config: config)
    }
}

struct RemoteConfig: Equatable, Sendable, Codable {
    let enabled: Bool
    let flushIntervalSeconds: Int
    let maxBatchEvents: Int
    let minSdkVersions: [String: String]

    enum CodingKeys: String, CodingKey {
        case enabled
        case flushIntervalSeconds = "flush_interval_seconds"
        case maxBatchEvents = "max_batch_events"
        case minSdkVersions = "min_sdk_versions"
    }
}

struct CachedConfig: Equatable, Sendable, Codable {
    let etag: String?
    let config: RemoteConfig
}

/* Whether `version` is older than `minimum`, both plain x.y.z. */
func isOlderVersion(_ version: String, than minimum: String) -> Bool {
    func parts(_ value: String) -> [Int] {
        value.split(whereSeparator: { $0 == "." || $0 == "-" }).prefix(3).map { Int($0) ?? 0 }
    }
    let a = parts(version), b = parts(minimum)
    for i in 0..<3 {
        let x = i < a.count ? a[i] : 0, y = i < b.count ? b[i] : 0
        if x != y { return x < y }
    }
    return false
}

/* 1s doubling to a 5 minute cap, ±25% jitter, never sooner than the server's Retry-After, which
   is capped: a longer one would overflow the timer's nanoseconds and crash the app. */
func backoffDelay(attempt: Int, retryAfter: TimeInterval?, random: Double) -> TimeInterval {
    let base = min(pow(2, Double(min(attempt, 20))), 300)
    return max(base * (0.75 + random * 0.5), min(retryAfter ?? 0, Defaults.maxRetryAfter))
}
