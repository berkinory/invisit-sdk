import Foundation
#if canImport(UIKit)
import UIKit
#endif

extension Runtime {
    static func live() -> Runtime {
        Runtime(
            http: URLSessionHTTPClient(),
            now: { Date() },
            random: { Double.random(in: 0..<1) },
            directory: FileStore.applicationSupport(),
            device: { await DeviceInfo.current() },
            isForeground: { await DeviceInfo.isForeground() },
            adoptPhaseInstall: { PhaseMigration.adopt(from: .standard) },
            deliversCrashReports: Platform.deliversCrashReports)
    }
}

enum DeviceInfo {
    @MainActor
    static func current() -> DeviceFacts {
        let info = Bundle.main.infoDictionary
        return DeviceFacts(
            platform: platform(),
            osVersion: osVersion(),
            model: model(),
            locale: Locale.preferredLanguages.first,
            timezone: TimeZone.current.identifier,
            appVersion: info?["CFBundleShortVersionString"] as? String,
            appBuild: info?["CFBundleVersion"] as? String,
            bundleId: Bundle.main.bundleIdentifier)
    }

    @MainActor
    static func isForeground() -> Bool {
        #if canImport(UIKit) && !os(watchOS)
        return UIApplication.shared.applicationState != .background
        #else
        return true
        #endif
    }

    @MainActor
    private static func platform() -> String {
        #if targetEnvironment(macCatalyst) || os(macOS)
        return "macos"
        #elseif os(iOS)
        if ProcessInfo.processInfo.isiOSAppOnMac { return "macos" }
        return UIDevice.current.userInterfaceIdiom == .pad ? "ipados" : "ios"
        #elseif os(tvOS)
        return "tvos"
        #elseif os(visionOS)
        return "visionos"
        #elseif os(watchOS)
        return "watchos"
        #elseif os(Windows)
        return "windows"
        #else
        return "linux"
        #endif
    }

    @MainActor
    private static func osVersion() -> String {
        #if canImport(UIKit) && !os(watchOS)
        return UIDevice.current.systemVersion
        #else
        let version = ProcessInfo.processInfo.operatingSystemVersion
        let base = "\(version.majorVersion).\(version.minorVersion)"
        return version.patchVersion > 0 ? "\(base).\(version.patchVersion)" : base
        #endif
    }

    /* The model as Apple names it (iPhone17,1), which also tells the variant apart. */
    private static func model() -> String? {
        if let simulated = ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"] { return simulated }
        #if os(macOS)
        var size = 0
        guard sysctlbyname("hw.model", nil, &size, nil, 0) == 0, size > 0 else { return nil }
        var bytes = [UInt8](repeating: 0, count: size)
        guard sysctlbyname("hw.model", &bytes, &size, nil, 0) == 0 else { return nil }
        return String(decoding: bytes.prefix(while: { $0 != 0 }), as: UTF8.self)
        #else
        var system = utsname()
        uname(&system)
        return withUnsafeBytes(of: &system.machine) { raw in
            String(decoding: raw.prefix(while: { $0 != 0 }), as: UTF8.self)
        }
        #endif
    }
}
