import Foundation

/* The SDK's state, owned by one actor. Calls arrive in order through the Dispatcher, each with
   the time the app made it, and never throw: a problem is a warning in the log. */
actor Core {
    let runtime: Runtime
    let options: InvisitOptions
    let endpoint: Endpoint
    let log: Log
    let store: FileStore

    var state = State()
    var queue = EventQueue()
    var device = DeviceFacts(platform: "ios")
    var paused: Paused?
    var ready = false
    var inForeground = true
    var launched = false
    var openedThisProcess = false
    /* The session that was running when the last process ended, for its crash report. */
    var previousRun: Session?
    var pendingAbnormalExit: (at: Date, session: Session)?
    var abnormalExitTimer: Task<Void, Never>?
    var persistTimer: Task<Void, Never>?
    /* With consent pending: when the app launched, and the calls made since, in memory only. */
    var pendingLaunch: Date?
    var held: [() -> Void] = []

    // Delivery, in Core+Delivery.swift.
    var flushing: Task<DrainResult, Never>?
    var retryTimer: Task<Void, Never>?
    var tickTimer: Task<Void, Never>?
    var attempt = 0
    var batchEvents = Defaults.batchEvents
    var configuredBatchEvents = Defaults.batchEvents
    var flushInterval = Defaults.flushInterval

    init(key: String, options: InvisitOptions, runtime: Runtime) {
        self.runtime = runtime
        self.options = options
        self.endpoint = Endpoint(host: options.host, key: key, http: runtime.http)
        self.log = Log(level: options.logLevel ?? (options.debug ? .warn : .none))
        self.store = FileStore(directory: runtime.directory)
    }

    /* A decision stored by setConsent outlives the options the app starts with. */
    var consented: Bool { state.consent ?? (options.consent == .granted) }

    func boot(at date: Date) async {
        if let data = store.read("state.json"), let stored = try? JSON.decode(State.self, from: data) {
            state = stored
        }
        if let data = store.read("queue.json") { queue = EventQueue(data: data) }
        device = await runtime.device()
        inForeground = await runtime.isForeground()
        previousRun = state.session
        if device.appVersion == nil { log.warn("The app's version is unknown: CFBundleShortVersionString is missing.") }

        if !consented { paused = .consent }
        if state.consent == nil && options.consent == .pending { pendingLaunch = date }
        if let cached = state.config { apply(cached.config) }
        if paused == nil {
            launch(at: date)
            startDelivery()
        }
        ready = true
        Task { await refreshConfig() }
    }

    func launch(at date: Date) {
        launched = true
        var installed = false
        if options.identity == .session {
            state.installId = nil
        } else {
            if let id = state.installId, let created = IDs.createdAt(installId: id),
               date.timeIntervalSince(created) > InstallLimits.maxAge {
                state.installId = nil
            }
            if state.installId == nil {
                let adopted = runtime.adoptPhaseInstall()
                state.installId = adopted ?? IDs.uuidv7(at: date)
                installed = adopted == nil && state.app == nil
            }
        }
        let release = device.release
        if options.lifecycle {
            for body in LaunchEvents.make(installed: installed, previous: state.app, current: release, opened: inForeground) {
                capture(body, at: date)
            }
            // A debugger stopping the app looks like an abnormal exit; development builds skip it.
            if state.running == true && !options.debug { noteAbnormalExit(at: date) }
        }
        state.app = release
        state.running = inForeground
        openedThisProcess = inForeground
        persistNow()
    }

    func screen(_ name: String, _ properties: [String: any InvisitValue]?, at date: Date) {
        if hold({ self.screen(name, properties, at: date) }) { return }
        guard let screen = Sanitize.screenName(name, problem) else { return }
        let props = mergeProperties(state.superProperties, Sanitize.properties(properties, problem))
        capture(.screenView(name: screen, properties: props), at: date)
    }

    func track(_ name: String, _ properties: [String: any InvisitValue]?, at date: Date) {
        if hold({ self.track(name, properties, at: date) }) { return }
        guard let event = Sanitize.eventName(name, problem) else { return }
        let props = mergeProperties(state.superProperties, Sanitize.properties(properties, problem))
        capture(.customEvent(name: event, properties: props), at: date)
    }

    func identify(
        _ userId: String?, set: [String: any InvisitValue]?, setOnce: [String: any InvisitValue]?,
        unset: [String], at date: Date
    ) {
        if hold({ self.identify(userId, set: set, setOnce: setOnce, unset: unset, at: date) }) { return }
        let id = userId.flatMap { Sanitize.userId($0, problem) }
        if userId != nil && id == nil { return }
        let keys = unset.filter { Sanitize.propertyKey($0, problem) }.prefix(Limits.maxUnsetKeys)
        let user = UserUpdate(
            id: id,
            set: Sanitize.properties(set, problem),
            setOnce: Sanitize.properties(setOnce, problem),
            unset: keys.isEmpty ? nil : Array(keys))
        guard !user.isEmpty else { return }
        if let id, id != state.userId { state.userId = id }
        capture(.identify(user), at: date)
    }

    func register(_ properties: [String: any InvisitValue]) {
        if hold({ self.register(properties) }) { return }
        guard let kept = Sanitize.properties(properties, problem) else { return }
        state.superProperties = (state.superProperties ?? [:]).merging(kept) { _, new in new }
        schedulePersist()
    }

    func unregister(_ name: String) {
        if hold({ self.unregister(name) }) { return }
        guard state.superProperties?.removeValue(forKey: name) != nil else { return }
        schedulePersist()
    }

    /* false stops collecting and forgets this install; true starts again. */
    func setConsent(_ granted: Bool, at date: Date) {
        let launchedAt = pendingLaunch ?? date
        let calls = held
        pendingLaunch = nil
        held = []
        if !granted {
            queue.clear()
            // The config is no one's data: kept in memory so a later grant still honours it.
            state = State(consent: false, config: state.config)
            launched = false
            pause(.consent)
        } else {
            state.consent = true
            if paused == .consent {
                paused = nil
                if let cached = state.config { apply(cached.config, launchedAt: launchedAt) }
                if paused == nil {
                    if !launched { launch(at: launchedAt) }
                    for call in calls { call() }
                    startDelivery()
                }
            }
        }
        persistNow()
    }

    /* true when consent is pending and the call waits for it. The cap is the queue's: past it the
       queue would drop the events anyway. */
    private func hold(_ call: @escaping () -> Void) -> Bool {
        guard pendingLaunch != nil else { return false }
        if held.count < QueueLimits.maxEvents { held.append(call) }
        return true
    }

    /* At sign-out: forgets the user and the registered properties, and starts a new session. */
    func reset() {
        if hold({ self.reset() }) { return }
        state.userId = nil
        state.superProperties = nil
        state.session = nil
        schedulePersist()
    }

    /* `session` files an event under a session other than the current one: a crash report under
       the run it ended. */
    func capture(_ body: EventBody, at date: Date, in session: Session? = nil) {
        guard paused == nil else { return }
        let session = session ?? currentSession(at: date)
        let event = AppEvent(
            eventId: IDs.uuidv7(at: date), occurredAt: Timestamp.iso(date), sessionId: session.id, body: body)
        queue.push(event, context: context(for: session), at: date)
        log.debug("Captured \(body.type).")
        schedulePersist()
        if queue.count >= QueueLimits.flushAtEvents { _ = startFlush() }
    }

    func currentSession(at date: Date) -> Session {
        let session = Session.at(state.session, date)
        state.session = session
        return session
    }

    private func context(for session: Session) -> BatchContext {
        let installId: String
        if options.identity == .session {
            // The session's own id stands in for the install's.
            installId = session.id
        } else {
            let id = state.installId ?? IDs.uuidv7(at: session.started)
            state.installId = id
            installId = id
        }
        return batchContext(
            installId: installId, identity: options.identity, device: device, userId: state.userId,
            debug: options.debug)
    }

    func schedulePersist() {
        guard persistTimer == nil else { return }
        persistTimer = Task {
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            guard !Task.isCancelled else { return }
            self.persistNow()
        }
    }

    /* Before consent is decided nothing is written; after a refusal, only the refusal. */
    func persistNow() {
        persistTimer?.cancel()
        persistTimer = nil
        do {
            if state.consent == false {
                try store.write("state.json", JSON.encode(State(consent: false)))
                store.remove("queue.json")
            } else if consented {
                try store.write("state.json", JSON.encode(state))
                if let data = queue.encoded() { try store.write("queue.json", data) }
            }
        } catch {
            log.warn("Storage: \(error.localizedDescription)")
        }
    }

    nonisolated var problem: (String) -> Void {
        { [log] message in log.warn(message) }
    }
}
