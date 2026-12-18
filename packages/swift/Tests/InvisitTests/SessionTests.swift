import Foundation
import Testing
@testable import Invisit

@Suite struct SessionTests {
    @Test func aNewSessionStartsAfterHalfAnHourAwayOrAtTwentyThreeHours() async throws {
        let app = Harness(options: InvisitOptions(lifecycle: false))
        await app.boot()
        await app.core.track("a", nil, at: app.now)
        app.clock.advance(29 * 60)
        await app.core.track("b", nil, at: app.now)
        app.clock.advance(31 * 60)
        await app.core.track("c", nil, at: app.now)
        // Active the whole time, but past the server's 24 hour limit for one session.
        for _ in 0..<(23 * 4) {
            app.clock.advance(15 * 60)
            await app.core.track("tick", nil, at: app.now)
        }
        await app.drain()

        let sessions = app.server.events.compactMap { $0["session_id"]?.string }
        #expect(sessions[0] == sessions[1])
        #expect(sessions[1] != sessions[2])
        let longest = Dictionary(grouping: app.server.events, by: { $0["session_id"]?.string ?? "" })
            .values.map(\.count).max()
        #expect(longest! <= 23 * 4)
        #expect(Set(sessions).count == 3)
    }

    @Test func aPhaseInstallKeepsItsIdAndIsNotANewInstall() async throws {
        let defaults = try #require(UserDefaults(suiteName: "invisit-tests-\(UUID().uuidString)"))
        let ulid = "01JD8X5Z6Q7R8S9T0V1W2X3Y4Z"
        defaults.set(try JSONEncoder().encode(ulid), forKey: PhaseMigration.deviceIdKey)
        defaults.set(Data("[]".utf8), forKey: "phase-analytics/offline-queue")
        let adopted = PhaseMigration.adopt(from: defaults)
        #expect(adopted == ulid)
        #expect(PhaseMigration.keys.allSatisfy { defaults.object(forKey: $0) == nil })

        let app = Harness(phaseInstall: adopted)
        await app.boot()
        await app.drain()
        #expect(app.server.batches.first?["install_id"]?.string == ulid)
        #expect(app.server.events.types() == ["app_opened"])
    }
}
