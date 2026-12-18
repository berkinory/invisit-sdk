#if canImport(UIKit) && !os(watchOS)
import UIKit

/* Foreground and background from UIApplication's notifications, which scene-based apps post as
   well. Backgrounding sends what is queued inside a background task, so the system lets the
   request finish before it suspends the app. */
@MainActor
enum AppLifecycle {
    static func observe(_ dispatcher: Dispatcher) {
        let center = NotificationCenter.default
        _ = center.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { backgrounded(dispatcher) }
        }
        _ = center.addObserver(forName: UIApplication.willEnterForegroundNotification, object: nil, queue: .main) { _ in
            dispatcher.send { core, at in await core.appState(foreground: true, at: at) }
        }
    }

    private static func backgrounded(_ dispatcher: Dispatcher) {
        let task = BackgroundTask()
        task.begin()
        let sent = dispatcher.send { core, at in
            await core.appState(foreground: false, at: at)
            await core.backgroundFlush()
            await task.end()
        }
        if !sent { task.end() }
    }
}

@MainActor
private final class BackgroundTask {
    private var id: UIBackgroundTaskIdentifier = .invalid

    func begin() {
        id = UIApplication.shared.beginBackgroundTask(withName: "invisit.flush") { [weak self] in
            MainActor.assumeIsolated { self?.end() }
        }
    }

    func end() {
        guard id != .invalid else { return }
        UIApplication.shared.endBackgroundTask(id)
        id = .invalid
    }
}

#elseif canImport(AppKit)
import AppKit

/* A Mac app has no background state to report; quitting is what ends a run normally, so the next
   launch does not count it as an abnormal exit. */
@MainActor
enum AppKitLifecycle {
    static func observe(_ dispatcher: Dispatcher) {
        _ = NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification, object: nil, queue: .main
        ) { _ in
            dispatcher.send { core, at in
                await core.appState(foreground: false, at: at)
                await core.backgroundFlush()
            }
        }
    }
}
#endif
