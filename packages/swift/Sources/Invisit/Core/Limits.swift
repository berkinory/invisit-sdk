import Foundation

/* What the collector accepts (packages/contracts app-events.ts), restated here because the SDK
   ships without the monorepo; the contract test fails if the two drift. */
enum SDK {
    static let name = "invisit-swift"
    static let version = "0.1.0"
}

enum Limits {
    static let eventNameMaxLength = 64
    static let screenNameMaxLength = 128
    static let propertyKeyMaxLength = 40
    static let propertyValueMaxLength = 256
    static let maxProperties = 32
    static let userIdMaxLength = 128
    static let maxUnsetKeys = 32
    static let appVersionMaxLength = 64
    static let bundleIdMaxLength = 155
    static let osVersionMaxLength = 32
    static let deviceModelMaxLength = 64
    static let localeMaxLength = 35
    static let timezoneMaxLength = 64
    static let crashNameMaxLength = 128
    static let crashMessageMaxLength = 1_024
    static let crashFrameTextMaxLength = 96
    static let maxCrashFrames = 32
    /* Below the collector's 1 MB: a batch is never the one refused for its size. */
    static let maxBatchBytes = 500_000
    static let maxBatchEvents = 100
}

/* A file on the device holds the queue, so it can keep more than the React Native SDK's
   AsyncStorage value: the shared spec's 5,000 events or 5 MB. */
enum QueueLimits {
    static let maxEvents = 5_000
    static let maxBytes = 5_000_000
    /* The collector refuses an event older than 72 hours: one that old is dropped here first. */
    static let maxAge: TimeInterval = 71 * 3_600
    static let flushAtEvents = 20
}

enum SessionLimits {
    /* As the server's: 30 minutes in the background ends a session. */
    static let inactivity: TimeInterval = 30 * 60
    /* The server refuses an event more than 24 hours after its session started. */
    static let maxLength: TimeInterval = 23 * 3_600
}

enum InstallLimits {
    /* An install id lives 13 months from its creation and is never extended (CNIL's
       audience-measurement condition); then a new one is minted. */
    static let maxAge: TimeInterval = 395 * 86_400
}

enum Defaults {
    static let host = URL(string: "https://api.invisit.dev")!
    static let flushInterval: TimeInterval = 30
    static let batchEvents = 50
    /* The longest a server may ask to wait. Past it the queued events are too old to send. */
    static let maxRetryAfter = QueueLimits.maxAge
    /* How long a launch after an abnormal exit waits for MetricKit to report a crash, which would
       explain that exit, before recording it as abnormal. */
    static let crashReportGrace: TimeInterval = 10
}
