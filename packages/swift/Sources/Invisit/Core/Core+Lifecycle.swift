import Foundation

/* Foreground and background, abnormal exits and crash reports. */
extension Core {
    func appState(foreground: Bool, at date: Date) async {
        guard foreground != inForeground else { return }
        inForeground = foreground
        guard ready, paused == nil else { return }
        if !foreground {
            if options.lifecycle { capture(.appBackgrounded, at: date) }
            state.running = false
            persistNow()
            return
        }
        device = await runtime.device()
        // The first open of a process launched into the background is still a cold start.
        if options.lifecycle { capture(.appOpened(cold: !openedThisProcess), at: date) }
        openedThisProcess = true
        state.running = true
        persistNow()
        _ = startFlush()
    }

    /* Sent before the system suspends the app, and written to disk whatever the network did. */
    func backgroundFlush() async {
        _ = await flush()
        persistNow()
    }

    /* The last run ended in the foreground without going to the background. A crash report may
       still arrive to explain it; only without one is it recorded as an abnormal exit (a watchdog
       kill or the system reclaiming memory). */
    func noteAbnormalExit(at date: Date) {
        let session = currentSession(at: date)
        guard options.crashes, runtime.deliversCrashReports else {
            capture(.appExitedAbnormally(reason: "unknown"), at: date, in: session)
            return
        }
        pendingAbnormalExit = (date, session)
        abnormalExitTimer = Task {
            try? await Task.sleep(nanoseconds: UInt64(Defaults.crashReportGrace * 1_000_000_000))
            guard !Task.isCancelled else { return }
            self.recordPendingAbnormalExit()
        }
    }

    private func recordPendingAbnormalExit() {
        guard let pending = pendingAbnormalExit else { return }
        pendingAbnormalExit = nil
        abnormalExitTimer = nil
        capture(.appExitedAbnormally(reason: "unknown"), at: pending.at, in: pending.session)
    }

    /* Crashes the platform reported for earlier runs, each filed under the session it ended when
       that session can still hold it. */
    func crashReports(_ reports: [CrashReport]) {
        guard ready, paused == nil, options.crashes else { return }
        let now = runtime.now()
        for report in reports {
            let at = min(report.occurredBy, now)
            if pendingAbnormalExit != nil, previousRun.map({ at >= $0.started }) ?? true {
                // The crash explains the last run's end: it is not also an abnormal exit.
                pendingAbnormalExit = nil
                abnormalExitTimer?.cancel()
                abnormalExitTimer = nil
            }
            let session = previousRun.flatMap { $0.contains(at) ? $0 : nil }
                ?? Session(id: IDs.uuidv7(at: at), started: at, last: at)
            capture(.crash(CrashMapping.info(report)), at: at, in: session)
        }
        persistNow()
    }
}
