import { uuidv7 } from './ids.ts'
import { LIMITS, SESSION_LIMITS } from './limits.ts'
import * as clean from './sanitize.ts'
import type { Session } from './state.ts'
import type {
  AppEventInput,
  BatchContext,
  DeviceFacts,
  Properties,
  PropertyValue,
} from './types.ts'

/* What the client decides without touching storage or the network. */

/* The session an event at `ms` belongs to: the current one, or a new one after 30 minutes without
   activity, at the session's maximum length, or for an event before it began. */
export function sessionAt(current: Session | undefined, ms: number): Session {
  if (
    current !== undefined &&
    ms >= current.startedMs &&
    ms - current.lastMs < SESSION_LIMITS.inactivityMs &&
    ms - current.startedMs < SESSION_LIMITS.maxLengthMs
  ) {
    current.lastMs = Math.max(current.lastMs, ms)
    return current
  }
  return { id: uuidv7(ms), startedMs: ms, lastMs: ms }
}

export function appVersionOf(device: DeviceFacts | null, fallback: string | undefined): string {
  return clean.label(device?.appVersion ?? fallback, LIMITS.appVersionMaxLength) ?? 'unknown'
}

export function batchContext(input: {
  readonly installId: string
  readonly mode: 'install' | 'session'
  readonly appVersion: string
  readonly device: DeviceFacts
  readonly userId: string | undefined
  readonly debug: boolean
}): BatchContext {
  const { device } = input
  const build = clean.label(device.appBuild, LIMITS.appVersionMaxLength)
  const osVersion = clean.label(device.osVersion, LIMITS.osVersionMaxLength)
  const model = clean.label(device.model, LIMITS.deviceModelMaxLength)
  return {
    install_id: input.installId,
    identity_mode: input.mode,
    app: {
      version: input.appVersion,
      ...(build ? { build } : {}),
      ...(device.bundleId ? { bundle_id: device.bundleId } : {}),
    },
    device: {
      platform: device.platform,
      ...(osVersion ? { os_version: osVersion } : {}),
      ...(model ? { model } : {}),
      ...(device.locale ? { locale: device.locale } : {}),
      ...(device.timezone ? { timezone: device.timezone } : {}),
    },
    ...(input.userId ? { user_id: input.userId } : {}),
    ...(input.debug ? { debug: true } : {}),
  }
}

/* Registered properties under the event's own, which win the places when both cannot fit. */
export function mergeProperties(
  shared: Readonly<Record<string, PropertyValue>> | undefined,
  own: Properties | undefined,
): Properties | undefined {
  if (!shared) return own
  const merged: Record<string, PropertyValue> = { ...shared, ...own }
  const keys = Object.keys(merged)
  if (keys.length <= LIMITS.maxProperties) return merged
  const first = Object.keys(own ?? {})
  return Object.fromEntries(
    [...first, ...keys.filter((key) => !first.includes(key))]
      .slice(0, LIMITS.maxProperties)
      .map((key) => [key, merged[key]!]),
  )
}

/* What a launch records: a new install or an update, how the last run ended, and the open. */
export function launchEvents(input: {
  readonly installed: boolean
  readonly previous: { readonly version: string; readonly build?: string } | undefined
  readonly version: string
  readonly build: string | undefined
  readonly endedAbnormally: boolean
}): AppEventInput[] {
  const { previous } = input
  const events: AppEventInput[] = []
  if (input.installed) events.push({ type: 'app_installed' })
  else if (previous && (previous.version !== input.version || previous.build !== input.build)) {
    events.push({
      type: 'app_updated',
      previous_version: previous.version,
      ...(previous.build ? { previous_build: previous.build } : {}),
    })
  }
  if (input.endedAbnormally) events.push({ type: 'app_exited_abnormally', reason: 'unknown' })
  events.push({ type: 'app_opened', cold: true })
  return events
}

export function crashEvent(error: unknown, fatal: boolean): AppEventInput {
  const name =
    error instanceof Error && error.name
      ? error.name
      : typeof error === 'string'
        ? 'Error'
        : 'Unknown'
  const message = error instanceof Error ? error.message : typeof error === 'string' ? error : ''
  return {
    type: 'crash',
    crash: {
      name: name.slice(0, 128),
      ...(message ? { message: message.slice(0, 1_024) } : {}),
      fatal,
    },
  }
}
