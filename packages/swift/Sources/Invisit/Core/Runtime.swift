import Foundation

/* What the core needs from the platform: the live one on a device, a fake in tests. */
struct Runtime: Sendable {
    var http: any HTTPClient
    var now: @Sendable () -> Date
    /* 0..<1, for the retry jitter. */
    var random: @Sendable () -> Double
    /* Where the state and queue files live; nil keeps them in memory only. */
    var directory: URL?
    var device: @Sendable () async -> DeviceFacts
    /* Whether the app is in front as the SDK starts; false for a launch into the background. */
    var isForeground: @Sendable () async -> Bool
    /* The Phase SDK's device id, taken over once (and its keys removed). */
    var adoptPhaseInstall: @Sendable () -> String?
    /* Whether the platform delivers crash reports after a launch (MetricKit). */
    var deliversCrashReports: Bool
}

struct Log: Sendable {
    let level: InvisitLogLevel

    func warn(_ message: @autoclosure () -> String) {
        if level >= .warn { print("[invisit] \(message())") }
    }

    func debug(_ message: @autoclosure () -> String) {
        if level >= .debug { print("[invisit] \(message())") }
    }
}

/* Why nothing is collected right now. */
enum Paused: Sendable {
    case consent
    /* The app is disabled in invisit. */
    case remote
    /* This SDK release is retired by the server's min_sdk_versions. */
    case dormant
    /* The key was refused: until the next launch. */
    case unauthorized
}

/* What a flush ended with; tests read it, the app never sees it. */
enum DrainResult: Equatable, Sendable {
    case drained
    case retrying(after: TimeInterval)
    /* A retry is already scheduled: its timer will send. */
    case waiting
    case stopped
}
