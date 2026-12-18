import { LIMITS } from './limits.ts'
import type { Properties, PropertyValue } from './types.ts'

const EVENT_NAME = /^[a-zA-Z0-9][a-zA-Z0-9_.:-]*$/
const PROPERTY_KEY = /^[a-zA-Z_][a-zA-Z0-9_.-]*$/
// oxlint-disable-next-line no-control-regex
const CONTROL = /[\u0000-\u001f\u007f]/g

export type Problem = (message: string) => void

/* A screen is shown as text: control characters go, and a long name is cut, not refused. */
export function screenName(raw: unknown, problem: Problem): string | null {
  if (typeof raw !== 'string') {
    problem('A screen name must be a string.')
    return null
  }
  const name = raw.replace(CONTROL, '').trim().slice(0, LIMITS.screenNameMaxLength)
  if (name === '') {
    problem('A screen name must not be empty.')
    return null
  }
  return name
}

export function eventName(raw: unknown, problem: Problem): string | null {
  if (typeof raw === 'string' && raw.length <= LIMITS.eventNameMaxLength && EVENT_NAME.test(raw)) {
    return raw
  }
  problem(
    `"${String(raw)}" is not an event name: up to ${LIMITS.eventNameMaxLength} letters, digits, _ . : or -, starting with a letter or digit.`,
  )
  return null
}

export function propertyKey(raw: string, problem: Problem): boolean {
  if (
    raw.length > LIMITS.propertyKeyMaxLength ||
    !PROPERTY_KEY.test(raw) ||
    raw.toLowerCase().startsWith('invisit_')
  ) {
    problem(`Property "${raw}" was left out: its name is not allowed.`)
    return false
  }
  return true
}

function propertyValue(key: string, raw: unknown, problem: Problem): PropertyValue | undefined {
  if (raw === null || typeof raw === 'boolean') return raw
  if (typeof raw === 'number') {
    if (Number.isFinite(raw)) return raw
    problem(`Property "${key}" was left out: ${raw} is not a finite number.`)
    return undefined
  }
  if (typeof raw === 'string') return raw.slice(0, LIMITS.propertyValueMaxLength)
  if (raw instanceof Date) return raw.toISOString()
  problem(`Property "${key}" was left out: only strings, numbers, booleans and null are kept.`)
  return undefined
}

/* What the collector would refuse is left out here, with a warning, so one bad property never costs
   the whole event. */
export function properties(raw: unknown, problem: Problem): Properties | undefined {
  if (raw === undefined || raw === null) return undefined
  if (typeof raw !== 'object' || Array.isArray(raw)) {
    problem('Properties must be an object.')
    return undefined
  }
  const kept: Record<string, PropertyValue> = {}
  let count = 0
  for (const [key, value] of Object.entries(raw)) {
    if (!propertyKey(key, problem)) continue
    const clean = propertyValue(key, value, problem)
    if (clean === undefined) continue
    if (count === LIMITS.maxProperties) {
      problem(`Only the first ${LIMITS.maxProperties} properties are kept.`)
      break
    }
    kept[key] = clean
    count += 1
  }
  return count === 0 ? undefined : kept
}

export function userId(raw: unknown, problem: Problem): string | null {
  if (typeof raw === 'number' && Number.isFinite(raw)) return String(raw)
  if (typeof raw === 'string' && raw !== '' && raw.length <= LIMITS.userIdMaxLength) return raw
  problem(`A user id must be a string of 1 to ${LIMITS.userIdMaxLength} characters.`)
  return null
}

/* A version or model is shown as text: control characters go, and it is cut to fit. */
export function label(raw: unknown, maxLength: number): string | undefined {
  if (typeof raw !== 'string') return undefined
  const value = raw.replace(CONTROL, '').trim().slice(0, maxLength)
  return value === '' ? undefined : value
}
