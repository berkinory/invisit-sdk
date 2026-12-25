import { QUEUE_LIMITS } from './limits.ts'
import type { AppEvent, BatchContext, KeyValueStorage } from './types.ts'

const QUEUE_KEY = 'invisit:queue'
const PERSIST_DELAY_MS = 500

interface Queued {
  readonly event: AppEvent
  /* The batch context it was captured under, by its key in `contexts`. */
  readonly ctx: string
  readonly ms: number
}

interface Dropped {
  overflow: number
  expired: number
}

interface Stored {
  readonly v: 1
  readonly contexts: Record<string, BatchContext>
  readonly events: Queued[]
  readonly dropped: Dropped
}

export interface Batch {
  readonly context: BatchContext
  readonly events: readonly AppEvent[]
  readonly dropped: Readonly<Dropped>
  /* How often the queue had been cleared when the batch was taken. */
  readonly clears: number
}

/* Events waiting to be sent, kept across launches. Every change is in memory at once and written
   to storage shortly after, or at once when the app goes to the background. */
export class EventQueue {
  private contexts: Record<string, BatchContext> = {}
  private events: Queued[] = []
  private dropped: Dropped = { overflow: 0, expired: 0 }
  private timer: ReturnType<typeof setTimeout> | null = null
  private writing: Promise<void> = Promise.resolve()
  private seq = 0
  private clears = 0
  private readonly storage: KeyValueStorage
  private readonly onError: (error: unknown) => void

  constructor(storage: KeyValueStorage, onError: (error: unknown) => void) {
    this.storage = storage
    this.onError = onError
  }

  async load(): Promise<void> {
    try {
      const raw = await this.storage.getItem(QUEUE_KEY)
      if (raw === null) return
      const stored = JSON.parse(raw) as Stored
      if (stored.v !== 1 || !Array.isArray(stored.events)) return
      this.contexts = stored.contexts
      this.events = [...stored.events, ...this.events]
      this.dropped.overflow += stored.dropped.overflow
      this.dropped.expired += stored.dropped.expired
    } catch (error) {
      this.onError(error)
    }
  }

  get size(): number {
    return this.events.length
  }

  push(event: AppEvent, context: BatchContext, ms: number): void {
    const ctx = this.contextKey(context)
    this.events.push({ event, ctx, ms })
    if (this.events.length > QUEUE_LIMITS.maxEvents) {
      this.events.shift()
      this.dropped.overflow += 1
    }
    this.schedule()
  }

  /* The oldest events that share one context, within the limits given. */
  next(nowMs: number, maxEvents: number, maxBytes: number): Batch | null {
    this.expire(nowMs)
    const first = this.events[0]
    if (first === undefined) return null
    const events: AppEvent[] = []
    let bytes = 0
    for (const item of this.events) {
      if (item.ctx !== first.ctx || events.length === maxEvents) break
      const size = JSON.stringify(item.event).length
      if (events.length > 0 && bytes + size > maxBytes) break
      events.push(item.event)
      bytes += size
    }
    return {
      context: this.contexts[first.ctx]!,
      events,
      dropped: { ...this.dropped },
      clears: this.clears,
    }
  }

  /* Removes what a batch carried, and the drop counts it reported. */
  settle(batch: Batch): void {
    const sent = new Set(batch.events.map((event) => event.event_id))
    this.events = this.events.filter((item) => !sent.has(item.event.event_id))
    // A clear since then already removed the counts this batch reported.
    if (batch.clears === this.clears) {
      this.dropped.overflow -= batch.dropped.overflow
      this.dropped.expired -= batch.dropped.expired
    }
    this.schedule()
  }

  clear(): void {
    this.events = []
    this.contexts = {}
    this.dropped = { overflow: 0, expired: 0 }
    this.clears += 1
    this.schedule()
  }

  async persist(): Promise<void> {
    if (this.timer !== null) {
      clearTimeout(this.timer)
      this.timer = null
    }
    const live = new Set(this.events.map((item) => item.ctx))
    for (const key of Object.keys(this.contexts)) if (!live.has(key)) delete this.contexts[key]
    const stored: Stored = {
      v: 1,
      contexts: this.contexts,
      events: this.events,
      dropped: this.dropped,
    }
    const value = JSON.stringify(stored)
    this.writing = this.writing
      .then(() => this.storage.setItem(QUEUE_KEY, value))
      .catch(this.onError)
    await this.writing
  }

  private schedule(): void {
    if (this.timer !== null) return
    this.timer = setTimeout(() => {
      this.timer = null
      void this.persist()
    }, PERSIST_DELAY_MS)
  }

  private expire(nowMs: number): void {
    const before = this.events.length
    this.events = this.events.filter((item) => nowMs - item.ms < QUEUE_LIMITS.maxAgeMs)
    const expired = before - this.events.length
    if (expired > 0) {
      this.dropped.expired += expired
      this.schedule()
    }
  }

  private contextKey(context: BatchContext): string {
    const json = JSON.stringify(context)
    for (const [key, known] of Object.entries(this.contexts)) {
      if (JSON.stringify(known) === json) return key
    }
    this.seq += 1
    const key = `${Date.now().toString(36)}.${this.seq}`
    this.contexts[key] = context
    return key
  }
}
