export type PropertyValue = string | number | boolean | null
export type Properties = Readonly<Record<string, PropertyValue>>

export type AppPlatform =
  | 'ios'
  | 'ipados'
  | 'android'
  | 'macos'
  | 'tvos'
  | 'watchos'
  | 'visionos'
  | 'windows'
  | 'linux'
  | 'web'

export interface UserUpdate {
  readonly id?: string
  readonly set?: Properties
  readonly set_once?: Properties
  readonly unset?: readonly string[]
}

interface Common {
  readonly event_id: string
  readonly occurred_at: string
  readonly session_id: string
}

export type AppEvent = Common &
  (
    | { readonly type: 'screen_view'; readonly name: string; readonly properties?: Properties }
    | { readonly type: 'custom_event'; readonly name: string; readonly properties?: Properties }
    | { readonly type: 'identify'; readonly user: UserUpdate }
    | { readonly type: 'app_installed' }
    | {
        readonly type: 'app_updated'
        readonly previous_version?: string
        readonly previous_build?: string
      }
    | { readonly type: 'app_opened'; readonly cold: boolean }
    | { readonly type: 'app_backgrounded' }
    | { readonly type: 'app_exited_abnormally'; readonly reason?: 'unknown' }
    | {
        readonly type: 'crash'
        readonly crash: {
          readonly name: string
          readonly message?: string
          readonly fatal: boolean
        }
      }
  )

/* Distributes over the union, so each type keeps its own fields. */
export type AppEventInput = AppEvent extends infer E
  ? E extends AppEvent
    ? Omit<E, keyof Common>
    : never
  : never

/* Everything a batch's envelope says besides its events: one batch never mixes two of these. */
export interface BatchContext {
  readonly install_id: string
  readonly identity_mode: 'install' | 'session'
  readonly app: { readonly version: string; readonly build?: string; readonly bundle_id?: string }
  readonly device: {
    readonly platform: AppPlatform
    readonly os_version?: string
    readonly model?: string
    readonly locale?: string
    readonly timezone?: string
  }
  readonly user_id?: string
  readonly debug?: boolean
}

export interface DeviceFacts {
  readonly platform: AppPlatform
  readonly osVersion?: string
  readonly model?: string
  readonly locale?: string
  readonly timezone?: string
  readonly appVersion?: string
  readonly appBuild?: string
  readonly bundleId?: string
}

export interface KeyValueStorage {
  getItem(key: string): Promise<string | null>
  setItem(key: string, value: string): Promise<void>
  removeItem(key: string): Promise<void>
}

export type AppState = 'active' | 'background'

/* What the SDK needs from the app's runtime: React Native's in the package, a fake in tests. */
export type Fetch = (url: string, init?: RequestInit) => Promise<Response>

export interface Runtime {
  readonly storage: KeyValueStorage
  readonly fetch: Fetch
  now(): number
  device(): DeviceFacts
  onAppState(listener: (state: AppState) => void): () => void
  onUncaughtError(listener: (error: unknown, fatal: boolean) => void): () => void
  /* Called when the device gets a connection back; absent where nothing reports connectivity. */
  onReconnect?(listener: () => void): () => void
  setTimer(callback: () => void, ms: number): () => void
}

export type LogLevel = 'none' | 'warn' | 'debug'

export interface InvisitOptions {
  /** The app's publishable key, `invisit_pk_…`, from the app's settings. */
  readonly key: string
  /** Where the collector is: https://api.invisit.dev unless invisit support gives you another. */
  readonly host?: string
  /**
   * `install` (the default) keeps one random id per install. `session` mints a new one each
   * session, so no two sessions can be tied together.
   */
  readonly identity?: 'install' | 'session'
  /**
   * Before a stored `setConsent` decision: `true` (the default) collects, `false` collects
   * nothing, and `'pending'` keeps events in memory only, writing nothing to the device, until
   * `setConsent(true)` sends them or `setConsent(false)` discards them.
   */
  readonly consent?: boolean | 'pending'
  /**
   * A development build: the server checks every event and answers as usual, and stores
   * nothing. Pass `__DEV__` to keep development out of your numbers.
   */
  readonly debug?: boolean
  /** Opens, backgrounding, installs and updates. Defaults to true. */
  readonly lifecycle?: boolean
  /** Uncaught JavaScript errors, as crashes. Defaults to true. */
  readonly crashes?: boolean
  /** The app's version, when neither expo-application nor react-native-device-info is installed. */
  readonly appVersion?: string
  /** Where the queue and ids live, instead of AsyncStorage (MMKV, for example). */
  readonly storage?: KeyValueStorage
  readonly logLevel?: LogLevel
}
