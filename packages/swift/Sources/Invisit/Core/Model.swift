import Foundation

/* The wire format of an app batch (packages/contracts app-events.ts). Events are queued on disk in
   the same encoding they are sent in, so one encoder is all the contract test has to check. */

enum PropertyValue: Equatable, Sendable, Codable {
    case string(String)
    case int(Int64)
    case double(Double)
    case bool(Bool)
    case null

    init(from decoder: any Decoder) throws {
        let value = try decoder.singleValueContainer()
        if value.decodeNil() { self = .null }
        else if let bool = try? value.decode(Bool.self) { self = .bool(bool) }
        else if let int = try? value.decode(Int64.self) { self = .int(int) }
        else if let double = try? value.decode(Double.self) { self = .double(double) }
        else { self = .string(try value.decode(String.self)) }
    }

    func encode(to encoder: any Encoder) throws {
        var value = encoder.singleValueContainer()
        switch self {
        case .string(let string): try value.encode(string)
        case .int(let int): try value.encode(int)
        case .double(let double): try value.encode(double)
        case .bool(let bool): try value.encode(bool)
        case .null: try value.encodeNil()
        }
    }
}

typealias Properties = [String: PropertyValue]

struct UserUpdate: Equatable, Sendable, Codable {
    var id: String?
    var set: Properties?
    var setOnce: Properties?
    var unset: [String]?

    enum CodingKeys: String, CodingKey {
        case id, set, unset
        case setOnce = "set_once"
    }

    var isEmpty: Bool { id == nil && set == nil && setOnce == nil && unset == nil }
}

struct CrashFrame: Equatable, Sendable, Codable {
    var fn: String?
    var file: String?
    var line: Int?
    var col: Int?
}

struct CrashInfo: Equatable, Sendable, Codable {
    var name: String
    var message: String?
    var fatal: Bool
    var frames: [CrashFrame]?
}

enum EventBody: Equatable, Sendable {
    case screenView(name: String, properties: Properties?)
    case customEvent(name: String, properties: Properties?)
    case identify(UserUpdate)
    case appInstalled
    case appUpdated(previousVersion: String?, previousBuild: String?)
    case appOpened(cold: Bool)
    case appBackgrounded
    case appExitedAbnormally(reason: String?)
    case crash(CrashInfo)

    var type: String {
        switch self {
        case .screenView: "screen_view"
        case .customEvent: "custom_event"
        case .identify: "identify"
        case .appInstalled: "app_installed"
        case .appUpdated: "app_updated"
        case .appOpened: "app_opened"
        case .appBackgrounded: "app_backgrounded"
        case .appExitedAbnormally: "app_exited_abnormally"
        case .crash: "crash"
        }
    }
}

struct AppEvent: Equatable, Sendable, Codable {
    let eventId: String
    let occurredAt: String
    let sessionId: String
    let body: EventBody

    private enum Keys: String, CodingKey {
        case type, name, properties, user, cold, reason, crash
        case eventId = "event_id", occurredAt = "occurred_at", sessionId = "session_id"
        case previousVersion = "previous_version", previousBuild = "previous_build"
    }

    init(eventId: String, occurredAt: String, sessionId: String, body: EventBody) {
        self.eventId = eventId
        self.occurredAt = occurredAt
        self.sessionId = sessionId
        self.body = body
    }

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        eventId = try c.decode(String.self, forKey: .eventId)
        occurredAt = try c.decode(String.self, forKey: .occurredAt)
        sessionId = try c.decode(String.self, forKey: .sessionId)
        let type = try c.decode(String.self, forKey: .type)
        switch type {
        case "screen_view", "custom_event":
            let name = try c.decode(String.self, forKey: .name)
            let properties = try c.decodeIfPresent(Properties.self, forKey: .properties)
            body = type == "screen_view"
                ? .screenView(name: name, properties: properties)
                : .customEvent(name: name, properties: properties)
        case "identify": body = .identify(try c.decode(UserUpdate.self, forKey: .user))
        case "app_installed": body = .appInstalled
        case "app_updated":
            body = .appUpdated(
                previousVersion: try c.decodeIfPresent(String.self, forKey: .previousVersion),
                previousBuild: try c.decodeIfPresent(String.self, forKey: .previousBuild))
        case "app_opened": body = .appOpened(cold: try c.decode(Bool.self, forKey: .cold))
        case "app_backgrounded": body = .appBackgrounded
        case "app_exited_abnormally":
            body = .appExitedAbnormally(reason: try c.decodeIfPresent(String.self, forKey: .reason))
        case "crash": body = .crash(try c.decode(CrashInfo.self, forKey: .crash))
        default:
            throw DecodingError.dataCorruptedError(
                forKey: .type, in: c, debugDescription: "unknown event type \(type)")
        }
    }

    func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: Keys.self)
        try c.encode(eventId, forKey: .eventId)
        try c.encode(occurredAt, forKey: .occurredAt)
        try c.encode(sessionId, forKey: .sessionId)
        try c.encode(body.type, forKey: .type)
        switch body {
        case .screenView(let name, let properties), .customEvent(let name, let properties):
            try c.encode(name, forKey: .name)
            try c.encodeIfPresent(properties, forKey: .properties)
        case .identify(let user): try c.encode(user, forKey: .user)
        case .appInstalled, .appBackgrounded: break
        case .appUpdated(let version, let build):
            try c.encodeIfPresent(version, forKey: .previousVersion)
            try c.encodeIfPresent(build, forKey: .previousBuild)
        case .appOpened(let cold): try c.encode(cold, forKey: .cold)
        case .appExitedAbnormally(let reason): try c.encodeIfPresent(reason, forKey: .reason)
        case .crash(let crash): try c.encode(crash, forKey: .crash)
        }
    }
}

/* Everything a batch's envelope says besides its events: one batch never mixes two of these. */
struct BatchContext: Equatable, Hashable, Sendable, Codable {
    struct App: Hashable, Sendable, Codable {
        var version: String
        var build: String?
        var bundleId: String?
        enum CodingKeys: String, CodingKey { case version, build, bundleId = "bundle_id" }
    }

    struct Device: Hashable, Sendable, Codable {
        var platform: String
        var osVersion: String?
        var model: String?
        var locale: String?
        var timezone: String?
        enum CodingKeys: String, CodingKey {
            case platform, model, locale, timezone, osVersion = "os_version"
        }
    }

    var installId: String
    var identityMode: String
    var app: App
    var device: Device
    var userId: String?
    var debug: Bool?

    enum CodingKeys: String, CodingKey {
        case app, device, debug
        case installId = "install_id", identityMode = "identity_mode", userId = "user_id"
    }
}

struct Dropped: Equatable, Sendable, Codable {
    var overflow = 0
    var expired = 0
}

/* The envelope as it is sent; `sent_at` is stamped on every attempt, so a retried offline batch
   corrects its clock against the moment it actually left the device. */
struct BatchBody: Encodable {
    let sentAt: String
    let context: BatchContext
    let dropped: Dropped
    let events: [AppEvent]

    private enum Keys: String, CodingKey {
        case sdk, events, dropped, overflow, expired, name, version
        case schemaVersion = "schema_version", sentAt = "sent_at"
    }

    func encode(to encoder: any Encoder) throws {
        try context.encode(to: encoder)
        var c = encoder.container(keyedBy: Keys.self)
        try c.encode(1, forKey: .schemaVersion)
        try c.encode(sentAt, forKey: .sentAt)
        var sdk = c.nestedContainer(keyedBy: Keys.self, forKey: .sdk)
        try sdk.encode(SDK.name, forKey: .name)
        try sdk.encode(SDK.version, forKey: .version)
        if dropped.overflow > 0 || dropped.expired > 0 {
            var counts = c.nestedContainer(keyedBy: Keys.self, forKey: .dropped)
            if dropped.overflow > 0 { try counts.encode(dropped.overflow, forKey: .overflow) }
            if dropped.expired > 0 { try counts.encode(dropped.expired, forKey: .expired) }
        }
        try c.encode(events, forKey: .events)
    }
}

enum JSON {
    static func encode<T: Encodable>(_ value: T) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(value)
    }

    static func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        try JSONDecoder().decode(type, from: data)
    }
}
