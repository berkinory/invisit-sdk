import Foundation
@testable import Invisit

/* The contract files scripts/write-spec.ts generates from packages/contracts (or, in the public
   SDK repo, the spec/ the mirror writes), found by walking up from this file. */
enum Spec {
    static let directory: URL? = {
        var url = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        while url.path != "/" {
            let candidate = url.appendingPathComponent("spec")
            if FileManager.default.fileExists(atPath: candidate.appendingPathComponent("app-fixtures.json").path) {
                return candidate
            }
            url.deleteLastPathComponent()
        }
        return nil
    }()

    static func load(_ name: String) throws -> JSONValue {
        guard let directory else {
            throw SpecMissing()
        }
        return try JSONValue.parse(Data(contentsOf: directory.appendingPathComponent(name)))
    }

    static var schema: JSONSchema { get throws { JSONSchema(root: try load("app-events.schema.json")) } }

    struct SpecMissing: Error, CustomStringConvertible {
        var description: String { "spec/app-fixtures.json not found: run `bun packages/swift/scripts/write-spec.ts` first." }
    }
}

final class TestClock: @unchecked Sendable {
    private let lock = NSLock()
    private var current = Date(timeIntervalSince1970: 1_797_498_000) // 2026-12-17T09:00:00Z

    var now: Date {
        lock.lock(); defer { lock.unlock() }
        return current
    }

    func advance(_ seconds: TimeInterval) {
        lock.lock(); current += seconds; lock.unlock()
    }
}

/* Answers like the collector: every event accepted, unless a test says otherwise. */
final class FakeServer: HTTPClient, @unchecked Sendable {
    private let lock = NSLock()
    private var received: [JSONValue] = []
    private let answer: @Sendable (JSONValue) -> HTTPResponse
    private let config: HTTPResponse?

    init(config: HTTPResponse? = nil, answer: @escaping @Sendable (JSONValue) -> HTTPResponse = FakeServer.accept) {
        self.answer = answer
        self.config = config
    }

    /* Every batch posted, refused ones included. */
    var batches: [JSONValue] {
        lock.lock(); defer { lock.unlock() }
        return received
    }

    var events: [JSONValue] { batches.flatMap { $0["events"]?.array ?? [] } }

    func send(_ request: HTTPRequest) async throws -> HTTPResponse {
        if request.url.path.hasSuffix("/v1/app/config") {
            return config ?? HTTPResponse(status: 404, headers: [:], body: Data())
        }
        let body = try JSONValue.parse(request.body ?? Data())
        record(body)
        return answer(body)
    }

    private func record(_ body: JSONValue) {
        lock.lock(); received.append(body); lock.unlock()
    }

    static func accept(_ body: JSONValue) -> HTTPResponse {
        let count = body["events"]?.array?.count ?? 0
        return status(200, #"{"accepted":\#(count),"duplicate":0,"rejected":[]}"#)
    }

    static func status(_ code: Int, _ body: String = "{}", headers: [String: String] = [:]) -> HTTPResponse {
        HTTPResponse(status: code, headers: headers, body: Data(body.utf8))
    }
}

struct Harness {
    let server: FakeServer
    let clock = TestClock()
    let core: Core

    init(
        server: FakeServer = FakeServer(),
        options: InvisitOptions = InvisitOptions(),
        directory: URL? = nil,
        phaseInstall: String? = nil,
        crashReports: Bool = false
    ) {
        self.server = server
        let clock = clock
        let runtime = Runtime(
            http: server,
            now: { clock.now },
            random: { 0.5 },
            directory: directory,
            device: {
                DeviceFacts(
                    platform: "ios", osVersion: "26.2", model: "iPhone17,1", locale: "tr-TR",
                    timezone: "Europe/Istanbul", appVersion: "3.4.1", appBuild: "812", bundleId: "dev.example.notes")
            },
            isForeground: { true },
            adoptPhaseInstall: { phaseInstall },
            deliversCrashReports: crashReports)
        core = Core(key: "invisit_pk_test", options: options, runtime: runtime)
    }

    var now: Date { clock.now }

    func boot() async {
        await core.boot(at: clock.now)
    }

    /* Sends everything queued, as many batches as it takes. */
    @discardableResult
    func drain() async -> DrainResult {
        await core.flush()
    }
}

extension Array where Element == JSONValue {
    func types() -> [String] { compactMap { $0["type"]?.string } }
}
