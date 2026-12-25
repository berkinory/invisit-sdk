import { Delivery } from './delivery.ts'
import { installCreatedMs, uuidv7 } from './ids.ts'
import {
  appVersionOf,
  batchContext,
  crashEvent,
  launchEvents,
  mergeProperties,
  sessionAt,
} from './events.ts'
import { DEFAULT_HOST, INSTALL_MAX_AGE_MS, LIMITS, QUEUE_LIMITS, SDK_NAME } from './limits.ts'
import { EventQueue } from './queue.ts'
import * as clean from './sanitize.ts'
import { adoptPhaseInstall, loadState, saveState, type Session, type State } from './state.ts'
import { fetchConfig, isOlderVersion, type CachedConfig, type Endpoint } from './transport.ts'
import type {
  AppEvent,
  AppEventInput,
  AppState,
  BatchContext,
  DeviceFacts,
  InvisitOptions,
  KeyValueStorage,
  LogLevel,
  Runtime,
  UserUpdate,
} from './types.ts'

export interface IdentifyTraits {
  /** Properties to keep on the user; a later value replaces an earlier one. */
  readonly set?: Record<string, unknown>
  /** Properties kept only the first time they are seen, like a signup date. */
  readonly setOnce?: Record<string, unknown>
  /** Property names to remove from the user. */
  readonly unset?: readonly string[]
}

/* Why nothing is collected right now. */
type Paused = 'consent' | 'remote' | 'dormant' | 'unauthorized'

/* The SDK: every public call returns at once and never throws into the app. Calls made before
   the stored state is loaded are held and replayed in order, with the time they were made. */
export class InvisitClient {
  private readonly runtime: Runtime
  private readonly sdkVersion: string
  private options: InvisitOptions | null = null
  private state: State = {}
  private queue: EventQueue | null = null
  private delivery: Delivery | null = null
  private device: DeviceFacts | null = null
  private ready = false
  private launched = false
  private held: (() => void)[] = []
  /* A setConsent while the stored state is read or the launch is recorded, applied after. */
  private earlyConsent: boolean | undefined = undefined
  /* Set while consent is pending: the launch waits for the decision. */
  private pendingLaunchMs: number | null = null
  private endpoint: Endpoint | null = null
  private paused: Paused | null = null
  private appState: AppState = 'active'
  private unsubscribe: (() => void)[] = []
  private saving: Promise<void> = Promise.resolve()

  constructor(runtime: Runtime, sdkVersion: string) {
    this.runtime = runtime
    this.sdkVersion = sdkVersion
  }

  init(options: InvisitOptions): void {
    if (this.options !== null) {
      // A provider mounting twice (React's strict mode) calls init again with the same key.
      if (options.key !== this.options.key) {
        this.log('warn', 'invisit is already initialized: an init with another key is ignored.')
      }
      return
    }
    if (typeof options.key !== 'string' || !options.key.startsWith('invisit_pk_')) {
      this.log('warn', 'The key must be the app key from its settings, starting with invisit_pk_.')
    }
    this.options = options
    const launchMs = this.runtime.now()
    void this.boot(options, launchMs).catch((error: unknown) => {
      this.log('warn', `invisit could not start: ${String(error)}`)
    })
  }

  screen(name: string, properties?: Record<string, unknown>): void {
    this.later((ms) => {
      const screen = clean.screenName(name, this.problem)
      if (screen === null) return
      const props = mergeProperties(
        this.state.superProperties,
        clean.properties(properties, this.problem),
      )
      this.capture(
        { type: 'screen_view', name: screen, ...(props ? { properties: props } : {}) },
        ms,
      )
    })
  }

  track(name: string, properties?: Record<string, unknown>): void {
    this.later((ms) => {
      const event = clean.eventName(name, this.problem)
      if (event === null) return
      const props = mergeProperties(
        this.state.superProperties,
        clean.properties(properties, this.problem),
      )
      this.capture(
        { type: 'custom_event', name: event, ...(props ? { properties: props } : {}) },
        ms,
      )
    })
  }

  /** Names who is signed in, and sets properties on them. Pass null to only set properties. */
  identify(userId: string | number | null, traits: IdentifyTraits = {}): void {
    this.later((ms) => {
      const id = userId === null ? null : clean.userId(userId, this.problem)
      if (userId !== null && id === null) return
      const set = clean.properties(traits.set, this.problem)
      const setOnce = clean.properties(traits.setOnce, this.problem)
      const unset = (traits.unset ?? [])
        .filter((key) => clean.propertyKey(key, this.problem))
        .slice(0, LIMITS.maxUnsetKeys)
      const user: UserUpdate = {
        ...(id !== null ? { id } : {}),
        ...(set ? { set } : {}),
        ...(setOnce ? { set_once: setOnce } : {}),
        ...(unset.length > 0 ? { unset } : {}),
      }
      if (Object.keys(user).length === 0) return
      if (id !== null && id !== this.state.userId) {
        this.state.userId = id
        this.save()
      }
      this.capture({ type: 'identify', user }, ms)
    })
  }

  /** Properties sent with every screen and event from now on, across launches. */
  register(properties: Record<string, unknown>): void {
    this.later(() => {
      const kept = clean.properties(properties, this.problem)
      if (!kept) return
      this.state.superProperties = { ...this.state.superProperties, ...kept }
      this.save()
    })
  }

  unregister(name: string): void {
    this.later(() => {
      if (!this.state.superProperties || !(name in this.state.superProperties)) return
      const rest = { ...this.state.superProperties }
      delete rest[name]
      this.state.superProperties = rest
      this.save()
    })
  }

  /** false stops collecting and forgets this install; true starts again. */
  setConsent(granted: boolean): void {
    if (!this.ready) {
      // Decided before the SDK was ready, or while it waits for this very decision.
      this.earlyConsent = granted
      if (this.pendingLaunchMs !== null) void this.decidePending()
      return
    }
    this.later(() => {
      if (!granted) {
        this.queue?.clear()
        this.state = { consent: false }
        this.launched = false
        // Turned off for another reason, it stays off for that one after a later yes.
        if (this.paused === null) this.pause('consent')
      } else {
        this.state.consent = true
        if (this.paused === 'consent') this.resume()
      }
      this.save()
    })
  }

  /** At sign-out: forgets the user and the registered properties, and starts a new session. */
  reset(): void {
    this.later(() => {
      delete this.state.userId
      delete this.state.superProperties
      delete this.state.session
      this.save()
    })
  }

  /** Sends what is queued now, instead of at the next interval. */
  flush(): Promise<void> {
    return this.delivery?.flush() ?? Promise.resolve()
  }

  private async boot(options: InvisitOptions, launchMs: number): Promise<void> {
    const storage = this.storage()
    const queue = new EventQueue(storage, (error) => this.log('warn', `Storage: ${String(error)}`))
    this.queue = queue
    const endpoint: Endpoint = {
      host: (options.host ?? DEFAULT_HOST).replace(/\/+$/, ''),
      key: options.key,
      sdkVersion: this.sdkVersion,
      fetch: this.runtime.fetch,
    }
    this.endpoint = endpoint
    this.delivery = new Delivery(this.runtime, queue, endpoint, {
      warn: (message) => this.log('warn', message),
      debug: (message) => this.log('debug', message),
      unauthorized: () => this.pause('unauthorized'),
    })

    const [state] = await Promise.all([loadState(storage), queue.load()])
    this.state = state
    this.device = this.runtime.device()
    if (this.device.appVersion === undefined && options.appVersion === undefined) {
      this.log(
        'warn',
        "The app's version is unknown: pass appVersion (Expo Go cannot report it), or install expo-application or react-native-device-info.",
      )
    }

    if (state.config) this.applyConfig(state.config)
    if ((this.earlyConsent ?? state.consent ?? options.consent ?? true) === 'pending') {
      // Nothing is stored or sent until setConsent: calls wait in memory, as before loading.
      this.pendingLaunchMs = launchMs
      this.log('debug', 'Waiting for setConsent: nothing is stored or sent until then.')
      return
    }
    await this.start(options, launchMs)
  }

  private async decidePending(): Promise<void> {
    const launchMs = this.pendingLaunchMs
    const options = this.options
    if (launchMs === null || options === null) return
    this.pendingLaunchMs = null
    await this.start(options, launchMs)
  }

  private async start(options: InvisitOptions, launchMs: number): Promise<void> {
    const decided = this.earlyConsent
    this.earlyConsent = undefined
    if (decided === false) {
      this.held.length = 0
      this.queue?.clear()
      this.state = { consent: false }
      this.save()
    } else if (decided === true && this.state.consent !== true) {
      this.state.consent = true
      this.save()
    }
    if (!this.consented() && this.paused === null) this.paused = 'consent'
    await this.begin(options, launchMs)

    this.unsubscribe.push(this.runtime.onAppState((next) => this.onAppState(next)))
    const reconnect = this.runtime.onReconnect?.(() => this.delivery?.reconnected())
    if (reconnect) this.unsubscribe.push(reconnect)
    if (options.crashes !== false) {
      this.unsubscribe.push(
        this.runtime.onUncaughtError((error, fatal) => this.onCrash(error, fatal)),
      )
    }
    if (this.endpoint) void this.refreshConfig(this.endpoint)
  }

  /* Records the launch unless this run already did, then runs the calls held meanwhile. */
  private async begin(options: InvisitOptions, launchMs: number): Promise<void> {
    if (this.paused === null && !this.launched) {
      this.ready = false
      await this.launch(options, launchMs)
    }
    this.ready = true
    const decided = this.earlyConsent
    this.earlyConsent = undefined
    if (decided === false) this.held.length = 0
    if (decided !== undefined) this.setConsent(decided)
    for (const call of this.held.splice(0)) call()
    if (this.paused === null) this.delivery?.start()
  }

  private async launch(options: InvisitOptions, launchMs: number): Promise<void> {
    let installed = false
    const created = this.state.installId ? installCreatedMs(this.state.installId) : null
    if (created !== null && launchMs - created > INSTALL_MAX_AGE_MS) delete this.state.installId
    if (this.identityMode() === 'install' && this.state.installId === undefined) {
      const adopted = await adoptPhaseInstall(this.storage())
      if (this.earlyConsent === false) return
      this.state.installId = adopted ?? uuidv7(launchMs)
      // An expired id renewed is the same app on the same device, not a new install.
      installed = adopted === null && this.state.app === undefined
    }
    const version = appVersionOf(this.device, options.appVersion)
    const build = clean.label(this.device?.appBuild, LIMITS.appVersionMaxLength)
    if (options.lifecycle !== false) {
      const events = launchEvents({
        installed,
        previous: this.state.app,
        version,
        build,
        // A development reload ends the JavaScript without the app leaving the foreground.
        endedAbnormally: this.state.running === true && options.debug !== true,
      })
      for (const event of events) this.capture(event, launchMs)
    }
    this.state.app = { version, ...(build ? { build } : {}) }
    this.state.running = this.appState === 'active'
    this.launched = true
    this.save()
  }

  private onAppState(next: AppState): void {
    if (next === this.appState) return
    this.appState = next
    if (!this.ready || this.paused !== null) return
    const lifecycle = this.options?.lifecycle !== false
    const ms = this.runtime.now()
    if (next === 'background') {
      if (lifecycle) this.capture({ type: 'app_backgrounded' }, ms)
      this.state.running = false
      this.save()
      void this.flush().then(() => this.queue?.persist())
      return
    }
    this.device = this.runtime.device()
    if (lifecycle) this.capture({ type: 'app_opened', cold: false }, ms)
    this.state.running = true
    this.save()
    void this.flush()
  }

  private onCrash(error: unknown, fatal: boolean): void {
    if (!this.ready || this.paused !== null) return
    this.capture(crashEvent(error, fatal), this.runtime.now())
    if (fatal) {
      // Reported here, so the next launch must not count it again as an abnormal exit.
      this.state.running = false
      this.save()
      void this.queue?.persist()
    }
  }

  private async refreshConfig(endpoint: Endpoint): Promise<void> {
    const next = await fetchConfig(endpoint, this.state.config ?? null)
    if (next === null) return
    this.state.config = next
    this.save()
    this.applyConfig(next)
  }

  private applyConfig({ config }: CachedConfig): void {
    const minimum = config.min_sdk_versions[SDK_NAME]
    const dormant = minimum !== undefined && isOlderVersion(this.sdkVersion, minimum)
    if (!config.enabled || dormant) {
      if (dormant)
        this.log('warn', `This SDK release is retired: update ${SDK_NAME} to ${minimum} or later.`)
      this.queue?.clear()
      this.pause(config.enabled ? 'dormant' : 'remote')
      return
    }
    this.delivery?.configure({
      intervalMs: config.flush_interval_seconds * 1_000,
      batchEvents: config.max_batch_events,
    })
    if (this.paused === 'remote' || this.paused === 'dormant') {
      if (this.consented()) this.resume()
      else this.pause('consent')
    }
  }

  private pause(reason: Paused): void {
    this.paused = reason
    this.delivery?.stop()
  }

  private resume(): void {
    this.paused = null
    if (!this.ready || this.options === null) return
    void this.begin(this.options, this.runtime.now()).catch((error: unknown) => {
      this.log('warn', `invisit could not start: ${String(error)}`)
    })
  }

  /* A decision stored by setConsent outlives the options the app starts with. */
  private consented(): boolean {
    return (this.state.consent ?? this.options?.consent ?? true) === true
  }

  /* Runs now, or once the stored state is loaded, with the time the call was made. */
  private later(run: (ms: number) => void): void {
    const ms = this.runtime.now()
    const guarded = () => {
      try {
        run(ms)
      } catch (error) {
        this.log('warn', `invisit: ${String(error)}`)
      }
    }
    if (this.options === null) {
      this.log('warn', 'Call init before tracking: this call was ignored.')
      return
    }
    if (this.ready) guarded()
    else {
      // Held in memory only, so a cap: the oldest goes first.
      if (this.held.length >= QUEUE_LIMITS.maxEvents) this.held.shift()
      this.held.push(guarded)
    }
  }

  private capture(input: AppEventInput, ms: number): void {
    if (this.paused !== null || this.queue === null) return
    const session = this.session(ms)
    const event = {
      ...input,
      event_id: uuidv7(ms),
      occurred_at: new Date(ms).toISOString(),
      session_id: session.id,
    } as AppEvent
    this.queue.push(event, this.context(session), ms)
    this.log('debug', `Captured ${input.type}${'name' in input ? ` ${input.name}` : ''}.`)
    if (this.queue.size >= QUEUE_LIMITS.flushAtEvents) void this.flush()
  }

  private session(ms: number): Session {
    const session = sessionAt(this.state.session, ms)
    if (session !== this.state.session) {
      this.state.session = session
      this.save()
    }
    return session
  }

  private context(session: Session): BatchContext {
    const mode = this.identityMode()
    if (mode === 'install' && this.state.installId === undefined) {
      // Set at launch; minted here only when consent came after it.
      this.state.installId = uuidv7(session.startedMs)
      this.save()
    }
    return batchContext({
      // In session mode the session's own id stands in for the install's.
      installId: mode === 'install' ? this.state.installId! : session.id,
      mode,
      appVersion: appVersionOf(this.device, this.options?.appVersion),
      device: this.device ?? this.runtime.device(),
      userId: this.state.userId,
      debug: this.options?.debug === true,
    })
  }

  private storage(): KeyValueStorage {
    return this.options?.storage ?? this.runtime.storage
  }

  private identityMode(): 'install' | 'session' {
    return this.options?.identity === 'session' ? 'session' : 'install'
  }

  private save(): void {
    const snapshot = JSON.parse(JSON.stringify(this.state)) as State
    this.saving = this.saving
      .then(() => saveState(this.storage(), snapshot))
      .catch((error: unknown) => this.log('warn', `Storage: ${String(error)}`))
  }

  private problem = (message: string): void => this.log('warn', message)

  private log(level: Exclude<LogLevel, 'none'>, message: string): void {
    const configured = this.options?.logLevel ?? (this.options?.debug ? 'warn' : 'none')
    if (configured === 'none' || (configured === 'warn' && level === 'debug')) return
    if (level === 'debug') console.log(`[invisit] ${message}`)
    else console.warn(`[invisit] ${message}`)
  }
}
