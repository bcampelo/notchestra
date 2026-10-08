import Foundation
import Testing
@testable import NotchestraCore

@Suite struct RunStoreTests {
    let config = ReviewLoopConfig(executor: "a", reviewer: "b", workingDirectory: "/tmp/x", task: "t")

    @Test func runIdHasSortableFormat() throws {
        var components = DateComponents()
        (components.year, components.month, components.day) = (2026, 10, 7)
        (components.hour, components.minute, components.second) = (19, 45, 0)
        let date = try #require(Calendar.current.date(from: components))
        #expect(RunStore.makeRunId(date: date, suffix: "ab12") == "20261007-194500-ab12")
        #expect(RunStore.makeRunId().wholeMatch(of: /\d{8}-\d{6}-[0-9a-f]{4}/) != nil)
    }

    @Test func savesAndReadsRecord() throws {
        let tmp = try TempDir()
        let store = RunStore(root: tmp.url)
        var record = RunRecord(runId: "20261007-120000-aaaa", workflow: "review-loop", config: config,
                               startedAt: Date(timeIntervalSince1970: 1_000_000))
        try store.save(record)
        record.outcome = .approved
        record.finishedAt = Date(timeIntervalSince1970: 1_000_060)
        record.rounds = 2
        try store.save(record)
        #expect(try store.record(runId: record.runId) == record)
    }

    @Test func appendsEventsAsJSONLines() throws {
        let tmp = try TempDir()
        let store = RunStore(root: tmp.url)
        let verdict = Verdict(approved: false, summary: "s", issues: [.init(severity: .medium, description: "d")])
        let events: [RunEvent] = [
            .runStarted(runId: "r", workflow: "review-loop"),
            .roundStarted(round: 1, maxRounds: 5),
            .agentStarted(agentId: "kiro", role: .executor),
            .agentOutput(agentId: "kiro", line: "hello \"world\""),
            .agentFinished(agentId: "kiro", exitCode: 0, duration: .milliseconds(1500)),
            .verdict(round: 1, verdict),
            .runFinished(.maxRoundsReached),
        ]
        for event in events { try store.append(event, runId: "r", at: Date(timeIntervalSince1970: 0)) }

        #expect(try store.events(runId: "r").map(\.event) == events)
        let text = try String(contentsOf: store.directory(for: "r").appendingPathComponent("events.jsonl"), encoding: .utf8)
        let lines = text.split(separator: "\n")
        #expect(lines.count == events.count)
        #expect(lines[0] == #"{"at":"1970-01-01T00:00:00Z","runId":"r","type":"runStarted","workflow":"review-loop"}"#)
        #expect(lines[4].contains(#""durationSeconds":1.5"#))
    }

    @Test func listsNewestFirstAndSkipsBrokenFolders() throws {
        let tmp = try TempDir()
        let store = RunStore(root: tmp.url)
        for id in ["20261007-100000-aaaa", "20261008-090000-bbbb", "20261006-230000-cccc"] {
            try store.save(RunRecord(runId: id, workflow: "review-loop", config: config, startedAt: Date()))
        }
        try FileManager.default.createDirectory(at: tmp.url.appendingPathComponent("garbage"), withIntermediateDirectories: true)
        #expect(store.list().map(\.runId) == ["20261008-090000-bbbb", "20261007-100000-aaaa", "20261006-230000-cccc"])
    }

    @Test func listOfMissingRootIsEmpty() {
        #expect(RunStore(root: URL(fileURLWithPath: "/nonexistent/runs")).list().isEmpty)
    }

    @Test func writesRoundFiles() throws {
        let tmp = try TempDir()
        let store = RunStore(root: tmp.url)
        try store.write("prompt", runId: "r", round: 3, file: "executor-prompt.md")
        try store.write(Verdict(approved: true, summary: "ok", issues: []), runId: "r", round: 3)
        let dir = tmp.url.appendingPathComponent("r/round-03")
        #expect(try String(contentsOf: dir.appendingPathComponent("executor-prompt.md"), encoding: .utf8) == "prompt")
        #expect(store.verdict(runId: "r", round: 3)?.approved == true)
        #expect(store.verdict(runId: "r", round: 4) == nil)
    }
}
