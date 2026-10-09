import Foundation
import Testing
@testable import NotchestraCore

@Suite struct RunEventCodingTests {
    private func roundTrip(_ event: RunEvent) throws -> (RunEvent, String) {
        let data = try RunStore.encoder(pretty: false).encode(StoredEvent(at: Date(timeIntervalSince1970: 0), event: event))
        let decoded = try RunStore.decoder().decode(StoredEvent.self, from: data)
        return (decoded.event, String(decoding: data, as: UTF8.self))
    }

    @Test func stderrLinesKeepTheirStream() throws {
        let (decoded, json) = try roundTrip(.agentOutput(agentId: "a", line: "boom", stream: .stderr))
        #expect(decoded == .agentOutput(agentId: "a", line: "boom", stream: .stderr))
        #expect(json.contains(#""stream":"stderr""#))
    }

    @Test func stdoutLinesStayCompactAndOldLogsStillDecode() throws {
        let (decoded, json) = try roundTrip(.agentOutput(agentId: "a", line: "ok"))
        #expect(decoded == .agentOutput(agentId: "a", line: "ok", stream: .stdout))
        #expect(!json.contains("stream"))
        // Phase 2 line format, without `stream`.
        let old = #"{"agentId":"kiro","at":"2026-10-07T23:00:56Z","line":"[tool] Creating fizzbuzz.py","type":"agentOutput"}"#
        let event = try RunStore.decoder().decode(StoredEvent.self, from: Data(old.utf8)).event
        #expect(event == .agentOutput(agentId: "kiro", line: "[tool] Creating fizzbuzz.py", stream: .stdout))
    }

    @Test func displayKindIsStoredOnlyWhenItIsNotText() throws {
        let (decoded, json) = try roundTrip(.agentOutput(agentId: "a", line: "$ swift test", kind: .command))
        #expect(decoded == .agentOutput(agentId: "a", line: "$ swift test", kind: .command))
        #expect(json.contains(#""kind":"command""#))
        #expect(!(try roundTrip(.agentOutput(agentId: "a", line: "ok")).1.contains("kind")))
        // A kind written by a newer version reads as text instead of failing the whole log.
        let newer = #"{"agentId":"a","at":"2026-10-07T23:00:56Z","kind":"hologram","line":"x","type":"agentOutput"}"#
        #expect(try RunStore.decoder().decode(StoredEvent.self, from: Data(newer.utf8)).event == .agentOutput(agentId: "a", line: "x"))
    }

    @Test func warningsRoundTrip() throws {
        let denied = RunEvent.warning(.permissionDenied(
            agentId: "claude", role: .reviewer, round: 2,
            denials: [PermissionDenial(tool: "Bash", detail: "python3 fizzbuzz.py")]
        ))
        #expect(try roundTrip(denied).0 == denied)
        #expect(try roundTrip(.warning(.noChanges(round: 1))).0 == .warning(.noChanges(round: 1)))
    }
}
