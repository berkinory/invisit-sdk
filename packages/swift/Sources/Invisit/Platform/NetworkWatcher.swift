#if canImport(Network)
import Foundation
import Network

/* A connection coming back cuts a pending retry's backoff short; the core ignores it when nothing
   is waiting. */
enum NetworkWatcher {
    static func start(_ dispatcher: Dispatcher) {
        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { path in
            guard path.status == .satisfied else { return }
            dispatcher.send { core, _ in await core.networkRestored() }
        }
        monitor.start(queue: DispatchQueue(label: "dev.invisit.network"))
        dispatcher.retain(monitor)
    }
}
#endif
