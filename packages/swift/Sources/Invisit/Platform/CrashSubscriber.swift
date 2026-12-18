#if canImport(MetricKit) && !os(tvOS) && !os(watchOS)
import Foundation
import MetricKit

/* MetricKit delivers a crash's diagnostic on a later launch; no signal handler is installed, so
   nothing here competes with Crashlytics or Sentry. Each report is mapped before it leaves
   MetricKit's queue, since its payload types are not Sendable. */
final class CrashSubscriber: NSObject, MXMetricManagerSubscriber, Sendable {
    private let dispatcher: Dispatcher

    private init(dispatcher: Dispatcher) {
        self.dispatcher = dispatcher
    }

    static func subscribe(_ dispatcher: Dispatcher) {
        let subscriber = CrashSubscriber(dispatcher: dispatcher)
        dispatcher.retain(subscriber)
        MXMetricManager.shared.add(subscriber)
    }

    func didReceive(_ payloads: [MXDiagnosticPayload]) {
        let reports = payloads.flatMap { payload in
            (payload.crashDiagnostics ?? []).map { Self.report($0, by: payload.timeStampEnd) }
        }
        guard !reports.isEmpty else { return }
        dispatcher.send { core, _ in await core.crashReports(reports) }
    }

    private static func report(_ diagnostic: MXCrashDiagnostic, by end: Date) -> CrashReport {
        var report = CrashReport(
            exceptionType: diagnostic.exceptionType?.intValue,
            exceptionCode: diagnostic.exceptionCode?.intValue,
            signal: diagnostic.signal?.intValue,
            terminationReason: diagnostic.terminationReason,
            callStackTree: diagnostic.callStackTree.jsonRepresentation(),
            occurredBy: end)
        if #available(iOS 17.0, macOS 14.0, *), let reason = diagnostic.exceptionReason {
            report.exceptionName = reason.exceptionName
            report.exceptionMessage = reason.composedMessage
        }
        return report
    }
}
#endif
