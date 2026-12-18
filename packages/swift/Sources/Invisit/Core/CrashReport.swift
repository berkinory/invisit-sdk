import Foundation

/* A crash as the platform reported it, after the process died: MetricKit's MXCrashDiagnostic on
   Apple platforms. Kept free of MetricKit so the mapping builds and runs everywhere. */
struct CrashReport: Sendable {
    var exceptionType: Int?
    var exceptionCode: Int?
    var signal: Int?
    var exceptionName: String?
    var exceptionMessage: String?
    var terminationReason: String?
    /* MXCallStackTree.jsonRepresentation(). */
    var callStackTree: Data?
    /* When the diagnostic window ended: the latest the crash can have happened. */
    var occurredBy: Date
}

enum CrashMapping {
    private static let machExceptions = [
        1: "EXC_BAD_ACCESS", 2: "EXC_BAD_INSTRUCTION", 3: "EXC_ARITHMETIC", 4: "EXC_EMULATION",
        5: "EXC_SOFTWARE", 6: "EXC_BREAKPOINT", 10: "EXC_CRASH", 11: "EXC_RESOURCE", 12: "EXC_GUARD",
    ]
    private static let signals = [
        4: "SIGILL", 5: "SIGTRAP", 6: "SIGABRT", 8: "SIGFPE", 9: "SIGKILL", 10: "SIGBUS",
        11: "SIGSEGV", 13: "SIGPIPE",
    ]

    /* Named by the Objective-C exception when there was one, else by the Mach exception or signal;
       frames are binary + offset, which needs no symbols on the device and groups the same crash. */
    static func info(_ report: CrashReport) -> CrashInfo {
        let name = report.exceptionName
            ?? report.exceptionType.flatMap { machExceptions[$0] }
            ?? report.signal.flatMap { signals[$0] }
            ?? "Crash"
        var details: [String] = []
        if let message = report.exceptionMessage { details.append(message) }
        if let reason = report.terminationReason { details.append(reason) }
        if let signal = report.signal { details.append(signals[signal] ?? "signal \(signal)") }
        if let code = report.exceptionCode { details.append("code \(code)") }
        let message = Sanitize.clip(details.joined(separator: ", "), Limits.crashMessageMaxLength)
        let frames = report.callStackTree.map(crashedThreadFrames) ?? []
        return CrashInfo(
            name: Sanitize.clip(name, Limits.crashNameMaxLength),
            message: message.isEmpty ? nil : message,
            fatal: true,
            frames: frames.isEmpty ? nil : frames)
    }

    /* MetricKit nests each caller under its callee's subFrames; the thread attributed to the crash
       is the one that matters. */
    static func crashedThreadFrames(_ json: Data) -> [CrashFrame] {
        guard let tree = try? JSONSerialization.jsonObject(with: json) as? [String: Any],
              let stacks = tree["callStacks"] as? [[String: Any]] else { return [] }
        let stack = stacks.first { $0["threadAttributed"] as? Bool == true } ?? stacks.first
        var frame = (stack?["callStackRootFrames"] as? [[String: Any]])?.first
        var frames: [CrashFrame] = []
        while let current = frame, frames.count < Limits.maxCrashFrames {
            let binary = current["binaryName"] as? String ?? "?"
            let offset = (current["offsetIntoBinaryTextSegment"] as? NSNumber)?.int64Value
            let text = offset.map { "\(binary) + \($0)" } ?? binary
            frames.append(CrashFrame(fn: Sanitize.clip(text, Limits.crashFrameTextMaxLength)))
            frame = (current["subFrames"] as? [[String: Any]])?.first
        }
        return frames
    }
}
