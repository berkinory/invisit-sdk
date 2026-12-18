import Foundation

/* Everything the SDK remembers besides its queue, in one file. */
struct State: Equatable, Sendable, Codable {
    var installId: String?
    /* The version and build of the last launch, to tell an update. */
    var app: AppRelease?
    var session: Session?
    var userId: String?
    var superProperties: Properties?
    /* Set while the app is in the foreground: found at launch, the last run ended without the app
       going to the background. */
    var running: Bool?
    var consent: Bool?
    var config: CachedConfig?
}

/* Two files in Application Support, written whole and atomically. Without a directory (tests, or a
   sandbox that refuses it) nothing outlives the process. */
struct FileStore: Sendable {
    let directory: URL?

    func read(_ name: String) -> Data? {
        guard let directory else { return nil }
        return try? Data(contentsOf: directory.appendingPathComponent(name))
    }

    func write(_ name: String, _ data: Data) throws {
        guard let directory else { return }
        try data.write(to: directory.appendingPathComponent(name), options: .atomic)
    }

    func remove(_ name: String) {
        guard let directory else { return }
        try? FileManager.default.removeItem(at: directory.appendingPathComponent(name))
    }

    /* Application Support/invisit, kept out of device backups: a restored phone is a new install. */
    static func applicationSupport() -> URL? {
        guard let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
        else { return nil }
        var directory = base.appendingPathComponent("invisit", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            #if canImport(Darwin)
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try? directory.setResourceValues(values)
            #endif
            return directory
        } catch {
            return nil
        }
    }
}

/* An app moving from Phase keeps its install: the Phase device id becomes the install id, so the
   history imported from Phase and what is sent from now on stay on one install. The Phase Swift
   SDK (github.com/Phase-Analytics/Phase-Swift, every release through 0.2.0) keeps its values in
   UserDefaults.standard as JSON-encoded Data under these keys. */
enum PhaseMigration {
    static let deviceIdKey = "phase-analytics/device-id"
    static let keys = [
        deviceIdKey,
        "phase-analytics/device-info",
        "phase-analytics/offline-queue",
        "phase-analytics/api-key",
    ]

    /* The Phase device id when there is a valid one; the Phase keys are removed either way. */
    static func adopt(from defaults: UserDefaults) -> String? {
        guard let data = defaults.data(forKey: deviceIdKey) else { return nil }
        let id = try? JSONDecoder().decode(String.self, from: data)
        for key in keys { defaults.removeObject(forKey: key) }
        guard let id, IDs.isInstallId(id) else { return nil }
        return id
    }
}
