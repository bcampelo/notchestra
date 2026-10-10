import Foundation
import Testing
@testable import NotchestraCore

@Suite struct RunLogTests {
    private let config = ReviewLoopConfig(executor: "kiro", reviewer: "claude", workingDirectory: "/tmp/x", task: "t")

    private var events: [RunEvent] {
        [
            .runStarted(runId: "r1", workflow: "review-loop"),
            .roundStarted(round: 1, maxRounds: 3),
            .agentStarted(agentId: "kiro", role: .executor),
            .agentOutput(agentId: "kiro", line: "✎ Edit a.swift", kind: .tool),
            .agentOutput(agentId: "kiro", line: "boom", stream: .stderr),
            .agentUsage(AgentCall(agentId: "kiro", role: .executor, round: 1, usage: nil)),
            .agentFinished(agentId: "kiro", exitCode: 0, duration: .seconds(3)),
            .agentStarted(agentId: "claude", role: .reviewer),
            .warning(.noChanges(round: 1)),
            .agentFinished(agentId: "claude", exitCode: 2, duration: .seconds(1)),
            .verdict(round: 1, Verdict(approved: false, summary: "Missing tests.", issues: [])),
            .runFinished(.reviewerFailed),
        ]
    }

    @Test func eventsBecomePlainLines() {
        #expect(RunLog.text(of: events) == """
        # Notchestra · review-loop · r1

        ── Round 1/3 ──
        ▶ kiro · executor
        ✎ Edit a.swift
        ! boom
        ▶ claude · reviewer
        ✗ claude exited with code 2
        ✗ Rejected: Missing tests.

        ■ reviewerFailed

        """)
        #expect(RunLog.lines(for: .verdict(round: 2, Verdict(approved: true, summary: "Ok.", issues: []))) == ["✓ Approved: Ok."])
        #expect(RunLog.text(of: []) == "")
    }

    @Test func storeAppendsTheLogWithTheEvents() throws {
        let dir = try TempDir()
        let store = RunStore(root: dir.url)
        for event in events.prefix(5) { try store.append(event, runId: "r1") }
        let log = try String(contentsOf: store.logURL(for: "r1"), encoding: .utf8)
        #expect(log == RunLog.text(of: Array(events.prefix(5))))
        try store.append(.agentUsage(AgentCall(agentId: "kiro", role: .executor, round: 1, usage: nil)), runId: "r1")
        #expect(try String(contentsOf: store.logURL(for: "r1"), encoding: .utf8) == log)
        // Already there: ensureLog leaves it as it is.
        #expect(store.ensureLog(runId: "r1") == store.logURL(for: "r1"))
        #expect(try String(contentsOf: store.logURL(for: "r1"), encoding: .utf8) == log)
    }

    @Test func ensureLogBuildsOldRunsFromTheirEvents() throws {
        let dir = try TempDir()
        let store = RunStore(root: dir.url)
        try store.save(RunRecord(runId: "r2", workflow: "review-loop", config: config, startedAt: Date()))
        for event in events { try store.append(event, runId: "r2") }
        try FileManager.default.removeItem(at: store.logURL(for: "r2"))
        let url = try #require(store.ensureLog(runId: "r2"))
        #expect(try String(contentsOf: url, encoding: .utf8) == RunLog.text(of: events))
        #expect(store.ensureLog(runId: "missing") == nil)
    }
}
