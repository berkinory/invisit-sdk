import Foundation
import Testing
@testable import Invisit

/* The SDK against the collector's own contract: what it sends must be what the server accepts, or
   an app loses its data without anyone noticing. */
@Suite struct ContractTests {
    @Test func validFixturesSurviveTheSDKsOwnEncoder() throws {
        let fixtures = try #require(try Spec.load("app-fixtures.json")["valid"]?.array)
        let envelopeOnly: Set<String> = ["schema_version", "sent_at", "sdk", "dropped", "events"]
        for fixture in fixtures {
            let name = fixture["name"]?.string ?? "?"
            let batch = try #require(fixture["batch"])
            let events = try #require(batch["events"])

            let decoded = try JSON.decode([AppEvent].self, from: events.data())
            #expect(try JSONValue.parse(JSON.encode(decoded)) == events, "events of \(name)")

            let context = JSONValue.object((batch.object ?? [:]).filter { !envelopeOnly.contains($0.key) })
            let decodedContext = try JSON.decode(BatchContext.self, from: context.data())
            #expect(try JSONValue.parse(JSON.encode(decodedContext)) == context, "context of \(name)")
        }
    }

    @Test func theSchemaCheckRefusesTheInvalidFixtures() throws {
        let schema = try Spec.schema
        let fixtures = try #require(try Spec.load("app-fixtures.json")["invalid"]?.array)
        for fixture in fixtures where fixture["structural"] == .bool(true) {
            #expect(!schema.errors(try #require(fixture["batch"])).isEmpty, "\(fixture["name"]?.string ?? "?")")
        }
        for fixture in try #require(try Spec.load("app-fixtures.json")["valid"]?.array) {
            #expect(schema.errors(try #require(fixture["batch"])) == [], "\(fixture["name"]?.string ?? "?")")
        }
    }

    @Test func everythingTheSDKSendsMatchesTheSchema() async throws {
        let schema = try Spec.schema
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        // A run that ends in the foreground, and a crash report the next launch receives.
        let first = Harness(directory: directory)
        await first.boot()
        await first.core.screen("Notes\n", ["count": 3, "sorted": true, "filter": Optional<String>.none], at: first.now)
        await first.core.track("note_created", ["words": 120.5, "at": first.now], at: first.now)
        await first.core.identify("usr_1", set: ["plan": "pro"], setOnce: ["signup": "apple"], unset: ["trial"], at: first.now)
        await first.core.register(["theme": "dark"])
        await first.core.appState(foreground: false, at: first.now)
        await first.core.appState(foreground: true, at: first.now)
        await first.core.reset()
        await first.core.track("signed_out", nil, at: first.now)
        await first.drain()
        await first.core.persistNow()

        let second = Harness(directory: directory, crashReports: false)
        await second.boot()
        await second.core.crashReports([CrashReport(
            exceptionType: 1, signal: 11, terminationReason: "Namespace SIGNAL, Code 11",
            callStackTree: Data(#"{"callStacks":[{"threadAttributed":true,"callStackRootFrames":[{"binaryName":"Notes","offsetIntoBinaryTextSegment":4096,"subFrames":[{"binaryName":"UIKitCore","offsetIntoBinaryTextSegment":512}]}]}]}"#.utf8),
            occurredBy: second.now)])
        await second.drain()

        let batches = first.server.batches + second.server.batches
        #expect(batches.flatMap { $0["events"]?.array ?? [] }.types() == [
            "app_installed", "app_opened", "screen_view", "custom_event", "identify", "app_backgrounded",
            "app_opened", "custom_event", "app_opened", "app_exited_abnormally", "crash",
        ])
        for batch in batches { #expect(schema.errors(batch) == []) }

        // A batch never mixes users: the identify and what follows it until reset carry the user.
        let users = first.server.batches.map { $0["user_id"]?.string }
        #expect(users == [nil, "usr_1", nil])
    }
}
