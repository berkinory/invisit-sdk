import Foundation

/// invisit for iOS apps. Call `Invisit.start(key:)` once, as early as the app starts.
///
/// Every call returns at once, never throws, and is safe from any thread. Calls are applied in
/// the order they were made, with the time they were made.
public enum Invisit {
    static let dispatcher = Dispatcher()

    /// Starts the SDK with the app's publishable key, `invisit_pk_…`, from its settings in invisit.
    public static func start(key: String, options: InvisitOptions = InvisitOptions()) {
        if !key.hasPrefix("invisit_pk_") {
            print("[invisit] The key must be the app key from its settings, starting with invisit_pk_.")
        }
        let runtime = Runtime.live()
        let core = Core(key: key, options: options, runtime: runtime)
        guard dispatcher.start(key: key, core: core, runtime: runtime) else { return }
        Platform.install(dispatcher, options: options)
    }

    /// Records a screen view.
    public static func screen(_ name: String, properties: [String: any InvisitValue]? = nil) {
        send { core, at in await core.screen(name, properties, at: at) }
    }

    /// Records an event: up to 64 letters, digits, `_ . : -`, starting with a letter or digit.
    public static func track(_ name: String, properties: [String: any InvisitValue]? = nil) {
        send { core, at in await core.track(name, properties, at: at) }
    }

    /// Names who is signed in, and sets properties on them. Pass nil to only set properties.
    ///
    /// - Parameters:
    ///   - set: Properties to keep on the user; a later value replaces an earlier one.
    ///   - setOnce: Properties kept only the first time they are seen, like a signup date.
    ///   - unset: Property names to remove from the user.
    public static func identify(
        _ userId: String?,
        set: [String: any InvisitValue]? = nil,
        setOnce: [String: any InvisitValue]? = nil,
        unset: [String] = []
    ) {
        send { core, at in await core.identify(userId, set: set, setOnce: setOnce, unset: unset, at: at) }
    }

    /// Properties sent with every screen and event from now on, across launches.
    public static func register(_ properties: [String: any InvisitValue]) {
        send { core, _ in await core.register(properties) }
    }

    public static func unregister(_ name: String) {
        send { core, _ in await core.unregister(name) }
    }

    /// false stops collecting and forgets this install; true starts again. Remembered across launches.
    /// With `consent: .pending`, true sends what the app did while it waited and false discards it.
    public static func setConsent(_ granted: Bool) {
        send { core, at in await core.setConsent(granted, at: at) }
    }

    /// At sign-out: forgets the user and the registered properties, and starts a new session.
    public static func reset() {
        send { core, _ in await core.reset() }
    }

    /// Sends what is queued now, instead of at the next interval. Returns once that send ends.
    public static func flush() async {
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            let sent = dispatcher.send { core, _ in
                let flushing = await core.startFlush()
                Task {
                    _ = await flushing.value
                    done.resume()
                }
            }
            if !sent { done.resume() }
        }
    }

    private static func send(_ command: @escaping Dispatcher.Command) {
        if !dispatcher.send(command) {
            print("[invisit] Call Invisit.start before tracking: this call was ignored.")
        }
    }
}
