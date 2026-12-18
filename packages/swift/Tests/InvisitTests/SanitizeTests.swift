import Foundation
import Testing
@testable import Invisit

/* What the collector would refuse is cut or left out on the device, so one bad property never
   costs the whole event and the batch still passes the contract. */
@Suite struct SanitizeTests {
    @Test func badPropertiesAreLeftOutAndTheEventStillSends() async throws {
        let app = Harness(options: InvisitOptions(lifecycle: false))
        await app.boot()
        var properties: [String: any InvisitValue] = [:]
        for n in 0..<40 { properties["p\(n < 10 ? "0" : "")\(n)"] = n }
        properties["invisit_internal"] = "x"
        properties["has space"] = "x"
        properties["nan"] = Double.nan
        properties["long"] = String(repeating: "a", count: 255) + "👍"
        await app.core.track("checkout", properties, at: app.now)
        await app.core.track("not an event name", nil, at: app.now)
        await app.core.screen("\u{0007}", nil, at: app.now)
        await app.drain()

        let events = app.server.events
        #expect(events.count == 1)
        let sent = try #require(events.first?["properties"]?.object)
        #expect(sent.count == 32)
        #expect(sent["invisit_internal"] == nil && sent["has space"] == nil && sent["nan"] == nil)
        // Cut by UTF-16 units without splitting the emoji.
        #expect(sent["long"] == .string(String(repeating: "a", count: 255)))
        for batch in app.server.batches { #expect(try Spec.schema.errors(batch) == []) }
    }

    @Test func registeredPropertiesGiveWayToTheEventsOwn() {
        let shared: Properties = Dictionary(uniqueKeysWithValues: (0..<30).map { ("s\($0)", .int(Int64($0))) })
        let own: Properties = ["s1": .string("mine"), "a": .bool(true), "b": .null, "c": .double(1.5)]
        let merged = mergeProperties(shared, own)!
        #expect(merged.count == 32)
        #expect(merged["s1"] == .string("mine"))
        #expect(merged["a"] == .bool(true) && merged["b"] == .null && merged["c"] == .double(1.5))
    }
}
