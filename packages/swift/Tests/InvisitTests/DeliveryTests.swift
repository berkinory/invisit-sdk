import Foundation
import Testing
@testable import Invisit

/* How the SDK answers each kind of response: a wrong answer either loses an app's data or retries
   a batch the server will never take. */
@Suite struct DeliveryTests {
    @Test func a413HalvesTheBatchUntilItFitsAndLosesNothing() async throws {
        let server = FakeServer { body in
            (body["events"]?.array?.count ?? 0) > 5 ? FakeServer.status(413) : FakeServer.accept(body)
        }
        let app = Harness(server: server, options: InvisitOptions(lifecycle: false))
        await app.boot()
        for n in 0..<12 { await app.core.track("e\(n)", nil, at: app.now) }

        #expect(await app.drain() == .drained)
        let accepted = server.batches.filter { ($0["events"]?.array?.count ?? 0) <= 5 }
        let names = accepted.flatMap { $0["events"]?.array ?? [] }.compactMap { $0["name"]?.string }
        #expect(names == (0..<12).map { "e\($0)" })
        #expect(server.batches.first?["events"]?.array?.count == 12)
    }

    @Test func a400DropsTheBatchAndDeliveryGoesOn() async throws {
        let refuseFirst = Refusals(1)
        let server = FakeServer { body in refuseFirst.next() ? FakeServer.status(400) : FakeServer.accept(body) }
        let app = Harness(server: server, options: InvisitOptions(lifecycle: false))
        await app.boot()
        await app.core.track("refused", nil, at: app.now)
        #expect(await app.drain() == .drained)
        await app.core.track("accepted", nil, at: app.now)
        #expect(await app.drain() == .drained)
        #expect(server.events.compactMap { $0["name"]?.string } == ["refused", "accepted"])
    }

    @Test func aBusyServerIsRetriedNoSoonerThanItsRetryAfter() async throws {
        let server = FakeServer { _ in FakeServer.status(503, headers: ["retry-after": "120"]) }
        let app = Harness(server: server, options: InvisitOptions(lifecycle: false))
        await app.boot()
        await app.core.track("kept", nil, at: app.now)

        #expect(await app.drain() == .retrying(after: 120))
        #expect(await app.drain() == .waiting)
        #expect(await app.core.queue.count == 1)
        // A connection coming back sends at once, without waiting out the backoff.
        await app.core.networkRestored()
        _ = await app.core.startFlush().value
        #expect(server.batches.count == 2)
    }

    @Test func backoffDoublesFromOneSecondToFiveMinutesWithinAQuarterEitherWay() {
        #expect(backoffDelay(attempt: 0, retryAfter: nil, random: 0) == 0.75)
        #expect(backoffDelay(attempt: 0, retryAfter: nil, random: 1) == 1.25)
        #expect(backoffDelay(attempt: 3, retryAfter: nil, random: 0.5) == 8)
        #expect(backoffDelay(attempt: 30, retryAfter: nil, random: 1) == 375)
        #expect(backoffDelay(attempt: 30, retryAfter: nil, random: 0) == 225)
        #expect(Transport.retryAfter("Wed, 17 Dec 2026 09:02:00 GMT", now: TestClock().now) == 120)
    }

    @Test func aRefusedKeyStopsSendingUntilTheNextLaunch() async throws {
        let server = FakeServer { _ in FakeServer.status(401) }
        let app = Harness(server: server, options: InvisitOptions(lifecycle: false))
        await app.boot()
        await app.core.track("first", nil, at: app.now)
        #expect(await app.drain() == .stopped)
        await app.core.track("second", nil, at: app.now)
        #expect(await app.drain() == .stopped)
        #expect(server.batches.count == 1)
    }

    @Test func aRetiredReleaseGoesDormantAndDropsItsQueue() async throws {
        let config = #"{"enabled":true,"flush_interval_seconds":30,"max_batch_events":50,"min_sdk_versions":{"invisit-swift":"99.0.0"}}"#
        let server = FakeServer(config: FakeServer.status(200, config, headers: ["etag": "\"v1\""]))
        let app = Harness(server: server)
        await app.boot()
        await app.core.refreshConfig()
        await app.core.track("never_sent", nil, at: app.now)
        #expect(await app.drain() == .stopped)
        #expect(await app.core.queue.count == 0)
        #expect(server.batches.isEmpty)
    }
}

/* Answers the first `count` calls with a refusal. */
final class Refusals: @unchecked Sendable {
    private let lock = NSLock()
    private var left: Int
    init(_ count: Int) { left = count }
    func next() -> Bool {
        lock.lock(); defer { lock.unlock() }
        left -= 1
        return left >= 0
    }
}
