import Foundation
import Testing
@testable import Invisit

/* Pending consent is a promise to the app's users: until they answer, nothing about them is
   written or sent; a no throws away what was held. */
@Suite struct ConsentTests {
    private func temporaryDirectory() throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    @Test func pendingHoldsEverythingInMemoryUntilGranted() async throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let app = Harness(options: InvisitOptions(consent: .pending), directory: directory)
        await app.boot()
        await app.core.screen("Notes", nil, at: app.now)
        await app.core.track("note_created", nil, at: app.now)
        await app.drain()
        await app.core.persistNow()
        #expect(app.server.batches.isEmpty)
        #expect(try FileManager.default.contentsOfDirectory(atPath: directory.path).isEmpty)

        await app.core.setConsent(true, at: app.now)
        await app.drain()
        #expect(app.server.events.types() == ["app_installed", "app_opened", "screen_view", "custom_event"])
    }

    @Test func pendingThenDeniedSendsNothingAndKeepsOnlyTheRefusal() async throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let app = Harness(options: InvisitOptions(consent: .pending), directory: directory)
        await app.boot()
        await app.core.track("note_created", nil, at: app.now)
        await app.core.setConsent(false, at: app.now)
        await app.drain()
        #expect(app.server.batches.isEmpty)
        let stored = try JSONValue.parse(Data(contentsOf: directory.appendingPathComponent("state.json")))
        #expect(stored == .object(["consent": .bool(false)]))

        let next = Harness(options: InvisitOptions(consent: .pending), directory: directory)
        await next.boot()
        await next.core.track("note_created", nil, at: next.now)
        await next.drain()
        #expect(next.server.batches.isEmpty)
    }
}
