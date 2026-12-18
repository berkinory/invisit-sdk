import { SDK_NAME } from './limits.ts'
import type { Batch } from './queue.ts'
import type { Fetch } from './types.ts'

export type SendOutcome =
  /* Every event was answered: accepted, a duplicate, or refused for good. */
  | { readonly kind: 'answered'; readonly rejected: readonly Rejection[] }
  /* The batch is too large: send fewer at once. */
  | { readonly kind: 'too_large' }
  /* The envelope itself was refused: it never will be accepted. */
  | { readonly kind: 'refused'; readonly status: number }
  /* The key is wrong or revoked: nothing more is sent until the next launch. */
  | { readonly kind: 'unauthorized' }
  | { readonly kind: 'retry'; readonly afterMs: number | null; readonly reason: string }

export interface Rejection {
  readonly event_id?: string
  readonly reason: string
  readonly message?: string
}

export interface Endpoint {
  readonly host: string
  readonly key: string
  readonly sdkVersion: string
  readonly fetch: Fetch
}

function retryAfterMs(response: Response): number | null {
  const header = response.headers.get('retry-after')
  if (header === null) return null
  const seconds = Number(header)
  if (Number.isFinite(seconds)) return Math.max(0, seconds * 1_000)
  const at = Date.parse(header)
  return Number.isNaN(at) ? null : Math.max(0, at - Date.now())
}

export async function sendBatch(
  endpoint: Endpoint,
  batch: Batch,
  sentAt: string,
): Promise<SendOutcome> {
  const { overflow, expired } = batch.dropped
  const body = {
    schema_version: 1,
    sent_at: sentAt,
    ...batch.context,
    sdk: { name: SDK_NAME, version: endpoint.sdkVersion },
    ...(overflow > 0 || expired > 0
      ? {
          dropped: {
            ...(overflow > 0 ? { overflow } : {}),
            ...(expired > 0 ? { expired } : {}),
          },
        }
      : {}),
    events: batch.events,
  }
  let response: Response
  try {
    response = await endpoint.fetch(`${endpoint.host}/v1/app/events`, {
      method: 'POST',
      headers: {
        authorization: `Bearer ${endpoint.key}`,
        'content-type': 'application/json',
      },
      body: JSON.stringify(body),
    })
  } catch (error) {
    return { kind: 'retry', afterMs: null, reason: String(error) }
  }

  if (response.ok) {
    try {
      const result = (await response.json()) as { rejected?: Rejection[] }
      return { kind: 'answered', rejected: result.rejected ?? [] }
    } catch {
      return { kind: 'answered', rejected: [] }
    }
  }
  if (response.status === 413) return { kind: 'too_large' }
  if (response.status === 401 || response.status === 403) return { kind: 'unauthorized' }
  if (response.status === 408 || response.status === 429 || response.status >= 500) {
    return { kind: 'retry', afterMs: retryAfterMs(response), reason: `HTTP ${response.status}` }
  }
  return { kind: 'refused', status: response.status }
}

export interface RemoteConfig {
  readonly enabled: boolean
  readonly flush_interval_seconds: number
  readonly max_batch_events: number
  readonly min_sdk_versions: Readonly<Record<string, string>>
}

export interface CachedConfig {
  readonly etag: string | null
  readonly config: RemoteConfig
}

/* The config as it stands, or null when it cannot be read: the caller keeps the last one. */
export async function fetchConfig(
  endpoint: Endpoint,
  cached: CachedConfig | null,
): Promise<CachedConfig | null> {
  try {
    const response = await endpoint.fetch(`${endpoint.host}/v1/app/config`, {
      headers: {
        authorization: `Bearer ${endpoint.key}`,
        ...(cached?.etag ? { 'if-none-match': cached.etag } : {}),
      },
    })
    if (response.status === 304) return cached
    if (!response.ok) return null
    const config = (await response.json()) as RemoteConfig
    if (typeof config.enabled !== 'boolean') return null
    return { etag: response.headers.get('etag'), config }
  } catch {
    return null
  }
}

/* Whether `version` is older than `minimum`, both plain x.y.z. */
export function isOlderVersion(version: string, minimum: string): boolean {
  const a = version.split(/[.-]/).map((part) => Number.parseInt(part, 10) || 0)
  const b = minimum.split('.').map((part) => Number.parseInt(part, 10) || 0)
  for (let i = 0; i < 3; i += 1) {
    if ((a[i] ?? 0) !== (b[i] ?? 0)) return (a[i] ?? 0) < (b[i] ?? 0)
  }
  return false
}
