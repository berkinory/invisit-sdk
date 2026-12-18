import Foundation

/* What the client decides without touching storage or the network. */

struct Session: Equatable, Sendable, Codable {
    let id: String
    let started: Date
    var last: Date

    /* The session an event at `date` belongs to: this one, or a new one after 30 minutes without
       activity, at the session's maximum length, or for an event before it began. */
    static func at(_ current: Session?, _ date: Date) -> Session {
        if var current,
           date >= current.started,
           date.timeIntervalSince(current.last) < SessionLimits.inactivity,
           date.timeIntervalSince(current.started) < SessionLimits.maxLength {
            current.last = max(current.last, date)
            return current
        }
        return Session(id: IDs.uuidv7(at: date), started: date, last: date)
    }

    /* Whether an event at `date` can still be filed under this session without the server
       refusing it as out of range. */
    func contains(_ date: Date) -> Bool {
        date >= started && date.timeIntervalSince(started) < SessionLimits.maxLength
    }
}

struct AppRelease: Equatable, Sendable, Codable {
    let version: String
    let build: String?
}

enum LaunchEvents {
    /* What a launch records: a new install or an update, and the open when the app is in front.
       An abnormal exit is decided separately, since a crash report may still explain it. */
    static func make(installed: Bool, previous: AppRelease?, current: AppRelease, opened: Bool) -> [EventBody] {
        var events: [EventBody] = []
        if installed {
            events.append(.appInstalled)
        } else if let previous, previous != current {
            events.append(.appUpdated(previousVersion: previous.version, previousBuild: previous.build))
        }
        if opened { events.append(.appOpened(cold: true)) }
        return events
    }
}

/* Registered properties under the event's own, which win the places when both cannot fit. */
func mergeProperties(_ shared: Properties?, _ own: Properties?) -> Properties? {
    guard let shared, !shared.isEmpty else { return own }
    let own = own ?? [:]
    var merged = shared.merging(own) { _, mine in mine }
    if merged.count > Limits.maxProperties {
        let order = own.keys.sorted() + shared.keys.sorted().filter { own[$0] == nil }
        let kept = Set(order.prefix(Limits.maxProperties))
        merged = merged.filter { kept.contains($0.key) }
    }
    return merged
}

func batchContext(
    installId: String,
    identity: InvisitIdentity,
    device: DeviceFacts,
    userId: String?,
    debug: Bool
) -> BatchContext {
    BatchContext(
        installId: installId,
        identityMode: identity.rawValue,
        app: .init(
            version: device.release.version,
            build: device.release.build,
            bundleId: Sanitize.bundleId(device.bundleId)),
        device: .init(
            platform: device.platform,
            osVersion: Sanitize.label(device.osVersion, Limits.osVersionMaxLength),
            model: Sanitize.label(device.model, Limits.deviceModelMaxLength),
            locale: Sanitize.locale(device.locale),
            timezone: Sanitize.timezone(device.timezone)),
        userId: userId,
        debug: debug ? true : nil)
}

/* What the platform tells about the device and the app. */
struct DeviceFacts: Equatable, Sendable {
    var platform: String
    var osVersion: String?
    var model: String?
    var locale: String?
    var timezone: String?
    var appVersion: String?
    var appBuild: String?
    var bundleId: String?

    var release: AppRelease {
        AppRelease(
            version: Sanitize.label(appVersion, Limits.appVersionMaxLength) ?? "unknown",
            build: Sanitize.label(appBuild, Limits.appVersionMaxLength))
    }
}
