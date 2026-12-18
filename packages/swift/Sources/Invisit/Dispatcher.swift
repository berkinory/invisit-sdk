import Foundation

/* Hands the app's calls to the core in the order they were made, stamped with when they were
   made. Unstructured tasks would not keep that order; one stream drained by one task does. The
   caller only takes a lock and appends, so no public call blocks or throws into the app. */
final class Dispatcher: @unchecked Sendable {
    typealias Command = @Sendable (Core, Date) async -> Void

    private let lock = NSLock()
    private var continuation: AsyncStream<(Command, Date)>.Continuation?
    private var now: (@Sendable () -> Date)?
    private var key: String?
    /* Observers the platform would otherwise release (MetricKit, the network monitor). */
    private var retained: [AnyObject] = []

    /* false when already started; the first start wins. */
    func start(key: String, core: Core, runtime: Runtime) -> Bool {
        let (stream, continuation) = AsyncStream.makeStream(of: (Command, Date).self)
        lock.lock()
        if self.continuation != nil {
            let sameKey = self.key == key
            lock.unlock()
            if !sameKey { print("[invisit] invisit is already started: a start with another key is ignored.") }
            return false
        }
        self.continuation = continuation
        self.now = runtime.now
        self.key = key
        lock.unlock()

        let launched = runtime.now()
        Task {
            await core.boot(at: launched)
            for await (command, at) in stream { await command(core, at) }
        }
        return true
    }

    /* false when the SDK is not started, and the call is dropped. */
    @discardableResult
    func send(_ command: @escaping Command) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard let continuation, let now else { return false }
        continuation.yield((command, now()))
        return true
    }

    func retain(_ object: AnyObject) {
        lock.lock()
        retained.append(object)
        lock.unlock()
    }
}
