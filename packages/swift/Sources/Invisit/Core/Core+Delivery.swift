import Foundation

/* Sends the queue in batches: on a timer, when enough has gathered, and when asked. A busy or
   unreachable server is retried with backoff; an answer the server gives for good is never
   retried. */
extension Core {
    func flush() async -> DrainResult {
        await startFlush().value
    }

    /* The flush in progress, or a new one. */
    func startFlush() -> Task<DrainResult, Never> {
        if let flushing { return flushing }
        let task = Task {
            let result = await self.drain()
            self.flushing = nil
            return result
        }
        flushing = task
        return task
    }

    func startDelivery() {
        tickTimer?.cancel()
        let interval = flushInterval
        tickTimer = Task {
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: UInt64(interval * 1_000_000_000))
                if Task.isCancelled { return }
                _ = self.startFlush()
            }
        }
    }

    func pause(_ reason: Paused) {
        paused = reason
        tickTimer?.cancel()
        retryTimer?.cancel()
        tickTimer = nil
        retryTimer = nil
    }

    /* The connection came back: a pending retry need not wait out its backoff. */
    func networkRestored() {
        guard paused == nil, retryTimer != nil else { return }
        retryTimer?.cancel()
        retryTimer = nil
        _ = startFlush()
    }

    private func drain() async -> DrainResult {
        if retryTimer != nil { return .waiting }
        while true {
            guard paused == nil else { return .stopped }
            let now = runtime.now()
            guard let batch = queue.next(now: now, maxEvents: batchEvents, maxBytes: Limits.maxBatchBytes)
            else { return .drained }
            switch await Transport.send(batch, sentAt: now, to: endpoint) {
            case .answered(let rejected):
                queue.settle(batch)
                log.debug("Sent \(batch.events.count) events.")
                attempt = 0
                batchEvents = configuredBatchEvents
                for rejection in rejected {
                    log.warn("An event was refused (\(rejection.reason))\(rejection.message.map { ": \($0)" } ?? ".")")
                }
            case .tooLarge:
                if batch.events.count > 1 {
                    batchEvents = max(1, batch.events.count / 2)
                } else {
                    queue.settle(batch)
                    log.warn("An event was too large to send and was dropped.")
                }
            case .refused(let status):
                queue.settle(batch)
                log.warn("A batch was refused (HTTP \(status)) and dropped.")
            case .unauthorized:
                log.warn("The app key was refused: check the key in your invisit app settings.")
                pause(.unauthorized)
                return .stopped
            case .retry(let after, let reason):
                let delay = backoffDelay(attempt: attempt, retryAfter: after, random: runtime.random())
                attempt += 1
                scheduleRetry(after: delay)
                log.debug("Sending failed (\(reason)): retrying in \(Int(delay))s.")
                return .retrying(after: delay)
            }
            schedulePersist()
        }
    }

    private func scheduleRetry(after delay: TimeInterval) {
        retryTimer = Task {
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            if Task.isCancelled { return }
            self.retryTimer = nil
            _ = self.startFlush()
        }
    }

    func refreshConfig() async {
        guard let next = await Transport.fetchConfig(endpoint, cached: state.config) else { return }
        if next != state.config {
            state.config = next
            schedulePersist()
        }
        apply(next.config)
    }

    /* enabled false, or a retired SDK release: drop the queue and collect nothing. `launchedAt` is
       when the app launched, for a launch that waited for consent. */
    func apply(_ config: RemoteConfig, launchedAt: Date? = nil) {
        let minimum = config.minSdkVersions[SDK.name]
        let dormant = minimum.map { isOlderVersion(SDK.version, than: $0) } ?? false
        if !config.enabled || dormant {
            if let minimum, dormant {
                log.warn("This SDK release is retired: update \(SDK.name) to \(minimum) or later.")
            }
            queue.clear()
            schedulePersist()
            pause(config.enabled ? .dormant : .remote)
            return
        }
        flushInterval = TimeInterval(max(1, config.flushIntervalSeconds))
        configuredBatchEvents = max(1, min(config.maxBatchEvents, Limits.maxBatchEvents))
        batchEvents = configuredBatchEvents
        if paused == .remote || paused == .dormant { paused = consented ? nil : .consent }
        guard ready, paused == nil else { return }
        if !launched { launch(at: launchedAt ?? runtime.now()) }
        startDelivery()
    }
}
