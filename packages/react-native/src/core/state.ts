import { isInstallId } from './ids.ts'
import type { CachedConfig } from './transport.ts'
import type { KeyValueStorage, PropertyValue } from './types.ts'

const STATE_KEY = 'invisit:state'

export interface Session {
  readonly id: string
  readonly startedMs: number
  lastMs: number
}

/* Everything the SDK remembers besides its queue, in one value. */
export interface State {
  installId?: string
  /* The version and build of the last launch, to tell an update. */
  app?: { readonly version: string; readonly build?: string }
  session?: Session
  userId?: string
  superProperties?: Record<string, PropertyValue>
  /* Set while the app is in the foreground: found at launch, the last run ended without the app
     going to the background or reporting a crash. */
  running?: boolean
  consent?: boolean
  config?: CachedConfig
}

export async function loadState(storage: KeyValueStorage): Promise<State> {
  const raw = await storage.getItem(STATE_KEY)
  if (raw === null) return {}
  try {
    const state = JSON.parse(raw) as State
    return typeof state === 'object' && state !== null ? state : {}
  } catch {
    return {}
  }
}

export function saveState(storage: KeyValueStorage, state: State): Promise<void> {
  return storage.setItem(STATE_KEY, JSON.stringify(state))
}

/* Where the Phase SDK kept its device id in AsyncStorage, and what else it left behind. */
const PHASE_DEVICE_ID_KEY = 'phase_analytics_phase-analytics_device-id'
const PHASE_KEYS = [
  PHASE_DEVICE_ID_KEY,
  'phase_analytics_phase-analytics_device-info',
  'phase_analytics_phase-analytics_offline-queue',
  'phase_analytics_phase-analytics_api-key',
]

/* An app moving from Phase keeps its install: the Phase device id becomes the install id, so the
   history imported from Phase and what is sent from now on stay on one install. */
export async function adoptPhaseInstall(storage: KeyValueStorage): Promise<string | null> {
  const raw = await storage.getItem(PHASE_DEVICE_ID_KEY)
  if (raw === null) return null
  let id: unknown = raw
  try {
    id = JSON.parse(raw)
  } catch {
    // Stored bare by some releases.
  }
  await Promise.all(PHASE_KEYS.map((key) => storage.removeItem(key).catch(() => {})))
  return isInstallId(id) ? id : null
}
