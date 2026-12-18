import Foundation

/* Wires the platform's notifications to the core. Each source lives in its own file, compiled
   only where its framework exists; on Linux this installs nothing. */
enum Platform {
    static var deliversCrashReports: Bool {
        #if canImport(MetricKit) && !os(tvOS) && !os(watchOS)
        return true
        #else
        return false
        #endif
    }

    static func install(_ dispatcher: Dispatcher, options: InvisitOptions) {
        #if canImport(UIKit) && !os(watchOS)
        Task { @MainActor in AppLifecycle.observe(dispatcher) }
        #elseif canImport(AppKit)
        Task { @MainActor in AppKitLifecycle.observe(dispatcher) }
        #endif
        #if canImport(MetricKit) && !os(tvOS) && !os(watchOS)
        if options.crashes { CrashSubscriber.subscribe(dispatcher) }
        #endif
        #if canImport(Network)
        NetworkWatcher.start(dispatcher)
        #endif
    }
}
