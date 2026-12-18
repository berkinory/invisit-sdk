/* What the collector accepts (packages/contracts app-events.ts), restated here because the SDK ships
   without the monorepo; the contract test in the monorepo fails if the two drift. */
export const SDK_NAME = 'invisit-react-native'

export const LIMITS = {
  eventNameMaxLength: 64,
  screenNameMaxLength: 128,
  propertyKeyMaxLength: 40,
  propertyValueMaxLength: 256,
  maxProperties: 32,
  userIdMaxLength: 128,
  maxUnsetKeys: 32,
  appVersionMaxLength: 64,
  osVersionMaxLength: 32,
  deviceModelMaxLength: 64,
  /* Below the collector's 1 MB: a batch is never the one refused for its size. */
  maxBatchBytes: 500_000,
  maxBatchEvents: 100,
} as const

/* AsyncStorage keeps the queue in one value, and Android reads a value through a 2 MB window:
   2,000 events stays well inside it. */
export const QUEUE_LIMITS = {
  maxEvents: 2_000,
  /* The collector refuses an event older than 72 hours: one that old is dropped here first. */
  maxAgeMs: 255_600_000, // 71 hours
  flushAtEvents: 20,
} as const

export const SESSION_LIMITS = {
  /* As the server's: 30 minutes in the background ends a session. */
  inactivityMs: 1_800_000, // 30 minutes
  /* The server refuses an event more than 24 hours after its session started. */
  maxLengthMs: 82_800_000, // 23 hours
} as const

/* An install id lives 13 months from its creation and is never extended (CNIL's audience
   measurement condition); then a new one is minted. */
export const INSTALL_MAX_AGE_MS = 34_128_000_000 // 395 days

export const DEFAULT_HOST = 'https://api.invisit.dev'
export const DEFAULT_FLUSH_INTERVAL_MS = 30_000
export const DEFAULT_BATCH_EVENTS = 50
