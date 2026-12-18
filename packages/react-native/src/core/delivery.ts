import { DEFAULT_BATCH_EVENTS, DEFAULT_FLUSH_INTERVAL_MS, LIMITS } from './limits.ts'
import type { EventQueue } from './queue.ts'
import { sendBatch, type Endpoint } from './transport.ts'
import type { Runtime } from './types.ts'

const BACKOFF_BASE_MS = 1_000
const BACKOFF_CAP_MS = 5 * 60_000

export interface DeliveryHooks {
  warn(message: string): void
  debug(message: string): void
  /* The key was refused: the client stops collecting until the next launch. */
  unauthorized(): void
}

/* Sends the queue in batches: on a timer, when enough has gathered, and when asked. A busy or
   unreachable server is retried with backoff; an answer the server gives for good is never retried. */
export class Delivery {
  private flushing: Promise<void> | null = null
  private attempt = 0
  private cancelRetry: (() => void) | null = null
  private cancelTick: (() => void) | null = null
  private batchEvents: number = DEFAULT_BATCH_EVENTS
  private configuredBatchEvents: number = DEFAULT_BATCH_EVENTS
  private intervalMs: number = DEFAULT_FLUSH_INTERVAL_MS
  private stopped = false
  private readonly runtime: Runtime
  private readonly queue: EventQueue
  private readonly endpoint: Endpoint
  private readonly hooks: DeliveryHooks

  constructor(runtime: Runtime, queue: EventQueue, endpoint: Endpoint, hooks: DeliveryHooks) {
    this.runtime = runtime
    this.queue = queue
    this.endpoint = endpoint
    this.hooks = hooks
  }

  configure(input: { intervalMs: number; batchEvents: number }): void {
    this.intervalMs = input.intervalMs
    this.configuredBatchEvents = Math.max(1, Math.min(input.batchEvents, LIMITS.maxBatchEvents))
    this.batchEvents = this.configuredBatchEvents
  }

  start(): void {
    this.stopped = false
    this.tick()
  }

  stop(): void {
    this.stopped = true
    this.cancelTick?.()
    this.cancelRetry?.()
    this.cancelTick = null
    this.cancelRetry = null
  }

  flush(): Promise<void> {
    if (this.stopped) return Promise.resolve()
    this.flushing ??= this.drain().finally(() => {
      this.flushing = null
    })
    return this.flushing
  }

  /* The device is back online: a send waiting out its backoff goes now, with the backoff reset. */
  reconnected(): void {
    if (this.cancelRetry === null) return
    this.cancelRetry()
    this.cancelRetry = null
    this.attempt = 0
    void this.flush()
  }

  private tick(): void {
    this.cancelTick?.()
    this.cancelTick = this.runtime.setTimer(() => {
      void this.flush()
      if (!this.stopped) this.tick()
    }, this.intervalMs)
  }

  private async drain(): Promise<void> {
    if (this.cancelRetry !== null) return
    for (;;) {
      if (this.stopped) return
      const now = this.runtime.now()
      const batch = this.queue.next(now, this.batchEvents, LIMITS.maxBatchBytes)
      if (batch === null) return
      const outcome = await sendBatch(this.endpoint, batch, new Date(now).toISOString())
      switch (outcome.kind) {
        case 'answered':
          this.queue.settle(batch)
          this.hooks.debug(`Sent ${batch.events.length} events.`)
          this.attempt = 0
          this.batchEvents = this.configuredBatchEvents
          for (const rejection of outcome.rejected) {
            this.hooks.warn(
              `An event was refused (${rejection.reason})${rejection.message ? `: ${rejection.message}` : '.'}`,
            )
          }
          break
        case 'too_large':
          if (batch.events.length > 1) {
            this.batchEvents = Math.max(1, Math.floor(batch.events.length / 2))
          } else {
            this.queue.settle(batch)
            this.hooks.warn('An event was too large to send and was dropped.')
          }
          break
        case 'refused':
          this.queue.settle(batch)
          this.hooks.warn(`A batch was refused (HTTP ${outcome.status}) and dropped.`)
          break
        case 'unauthorized':
          this.hooks.warn('The app key was refused: check the key in your invisit app settings.')
          this.hooks.unauthorized()
          return
        case 'retry': {
          const afterMs = this.scheduleRetry(outcome.afterMs)
          this.hooks.debug(
            `Sending failed (${outcome.reason}): retrying in ${Math.round(afterMs / 1_000)}s.`,
          )
          return
        }
      }
    }
  }

  private scheduleRetry(afterMs: number | null): number {
    const backoff = Math.min(BACKOFF_BASE_MS * 2 ** this.attempt, BACKOFF_CAP_MS)
    const jittered = backoff * (0.75 + Math.random() * 0.5)
    this.attempt += 1
    const delayMs = Math.max(jittered, afterMs ?? 0)
    this.cancelRetry = this.runtime.setTimer(() => {
      this.cancelRetry = null
      void this.flush()
    }, delayMs)
    return delayMs
  }
}
