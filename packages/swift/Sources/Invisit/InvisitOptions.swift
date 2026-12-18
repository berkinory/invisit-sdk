import Foundation

/// How long one install can be recognised.
public enum InvisitIdentity: String, Sendable {
    /// One random id per install, kept for up to 13 months.
    case install
    /// A new id every session, so no two sessions can be tied together.
    case session
}

public enum InvisitLogLevel: Int, Sendable, Comparable {
    case none, warn, debug

    public static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }
}

/// The consent an app starts with, before any `Invisit.setConsent` call. `true` and `false` work too.
public enum InvisitConsent: Sendable, ExpressibleByBooleanLiteral {
    case granted
    /// Asked, not yet answered: nothing leaves memory until the answer.
    case pending
    case denied

    public init(booleanLiteral granted: Bool) {
        self = granted ? .granted : .denied
    }
}

public struct InvisitOptions: Sendable {
    /// Where the collector is: https://api.invisit.dev unless invisit support gives you another.
    public var host: URL
    /// `.install` (the default) keeps one random id per install; `.session` mints one per session.
    public var identity: InvisitIdentity
    /// `.denied` (or `false`) collects nothing until `Invisit.setConsent(true)`. `.pending` holds
    /// this launch's calls in memory, writing nothing to disk, until `Invisit.setConsent` decides.
    public var consent: InvisitConsent
    /// A development build: the server checks every event and answers as usual, and stores nothing.
    public var debug: Bool
    /// Opens, backgrounding, installs, updates and abnormal exits.
    public var lifecycle: Bool
    /// Crashes, from the crash reports MetricKit delivers on the next launch.
    public var crashes: Bool
    /// Defaults to `.warn` in debug builds and `.none` otherwise.
    public var logLevel: InvisitLogLevel?

    public init(
        host: URL = URL(string: "https://api.invisit.dev")!,
        identity: InvisitIdentity = .install,
        consent: InvisitConsent = .granted,
        debug: Bool = false,
        lifecycle: Bool = true,
        crashes: Bool = true,
        logLevel: InvisitLogLevel? = nil
    ) {
        self.host = host
        self.identity = identity
        self.consent = consent
        self.debug = debug
        self.lifecycle = lifecycle
        self.crashes = crashes
        self.logLevel = logLevel
    }
}

/// A property value: a string, number, boolean, date or nil. Dates are sent as ISO 8601 text.
public protocol InvisitValue: Sendable {}

extension String: InvisitValue {}
extension Substring: InvisitValue {}
extension Bool: InvisitValue {}
extension Int: InvisitValue {}
extension Int8: InvisitValue {}
extension Int16: InvisitValue {}
extension Int32: InvisitValue {}
extension Int64: InvisitValue {}
extension UInt: InvisitValue {}
extension UInt8: InvisitValue {}
extension UInt16: InvisitValue {}
extension UInt32: InvisitValue {}
extension UInt64: InvisitValue {}
extension Double: InvisitValue {}
extension Float: InvisitValue {}
extension Date: InvisitValue {}
extension Optional: InvisitValue where Wrapped: InvisitValue {}

extension PropertyValue {
    /* nil for a type the contract has no place for. */
    init?(_ value: any InvisitValue) {
        switch value {
        case let value as String: self = .string(value)
        case let value as Substring: self = .string(String(value))
        case let value as Bool: self = .bool(value)
        case let value as Int: self = .int(Int64(value))
        case let value as Int8: self = .int(Int64(value))
        case let value as Int16: self = .int(Int64(value))
        case let value as Int32: self = .int(Int64(value))
        case let value as Int64: self = .int(value)
        case let value as UInt: self = Self.unsigned(UInt64(value))
        case let value as UInt8: self = .int(Int64(value))
        case let value as UInt16: self = .int(Int64(value))
        case let value as UInt32: self = .int(Int64(value))
        case let value as UInt64: self = Self.unsigned(value)
        case let value as Double: self = .double(value)
        case let value as Float: self = .double(Double(value))
        case let value as Date: self = .string(Timestamp.iso(value))
        case let value as OptionalValue: self = value.unwrapped.flatMap(PropertyValue.init) ?? .null
        default: return nil
        }
    }

    private static func unsigned(_ value: UInt64) -> PropertyValue {
        Int64(exactly: value).map(PropertyValue.int) ?? .double(Double(value))
    }
}

/* Lets an optional inside `any InvisitValue` be opened without knowing its wrapped type. */
private protocol OptionalValue {
    var unwrapped: (any InvisitValue)? { get }
}

extension Optional: OptionalValue where Wrapped: InvisitValue {
    fileprivate var unwrapped: (any InvisitValue)? { self.map { $0 } }
}
