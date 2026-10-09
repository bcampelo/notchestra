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

    /// Task runs recorded before `RunRecord.orchestra` get it on read, from `orchestra.json`; the file on
    /// disk stays as it was.
    @Test func recoversTheOrchestraOfOlderTaskRunsOnRead() throws {
        let tmp = try TempDir()
        let project = try TempDir()
        let store = RunStore(root: tmp.file("runs"), orchestras: tmp.file("orchestras"))
        var orchestra = OrchestraRecord(
            orchestraId: "o9", config: OrchestraConfig(request: "r", workingDirectory: project.url.path), startedAt: Date()
        )
        orchestra.tasks = ["t2": .init(status: .merged, runIds: ["old", "task"])]
        try OrchestraStore(root: tmp.file("orchestras")).save(orchestra)

        let worktree = tmp.file("worktrees/o9/t2").path
        let inWorktree = ReviewLoopConfig(executor: "a", reviewer: "b", workingDirectory: worktree, task: "t")
        try store.save(RunRecord(runId: "task", workflow: "review-loop", config: inWorktree, startedAt: Date()))
        try store.save(RunRecord(runId: "stray", workflow: "review-loop", config: inWorktree, startedAt: Date()))
        try store.save(RunRecord(runId: "plain", workflow: "review-loop", config: config, startedAt: Date()))

        let task = try store.record(runId: "task")
        #expect(task.orchestra == RunOrigin(orchestraId: "o9", taskId: "t2", projectPath: project.url.path))
        #expect(task.projectPath == project.url.path)
        #expect(task.projectName == project.url.lastPathComponent)
        #expect(store.list().first { $0.runId == "task" }?.orchestra?.taskId == "t2")
        // Not listed by the orchestra, or not in a worktree: left alone.
        #expect(try store.record(runId: "stray").orchestra == nil)
        #expect(try store.record(runId: "plain").orchestra == nil)
        #expect(try store.record(runId: "plain").projectPath == "/tmp/x")
        // Nothing written back.
        let raw = try String(contentsOf: store.directory(for: "task").appendingPathComponent("run.json"), encoding: .utf8)
        #expect(!raw.contains("orchestra"))
    }

    @Test func storesTheOrchestraOfNewTaskRuns() throws {
        let tmp = try TempDir()
        let store = RunStore(root: tmp.url)
        let origin = RunOrigin(orchestraId: "o1", taskId: "t1", projectPath: "/p/project")
        let record = RunRecord(runId: "r", workflow: "review-loop", config: config, startedAt: Date(timeIntervalSince1970: 0), orchestra: origin)
        try store.save(record)
        #expect(try store.record(runId: "r") == record)
        #expect(record.projectName == "project")
    }

    /// Without `orchestra.json` the project is the one, among the other runs' projects, that has the
    /// task's base commit. The origin is written back to `run.json` with nothing else changed.
    @Test func recoversTheProjectOfOrphanTaskRunsByTheBaseCommit() throws {
        let f = try ReviewLoopFixture()
        let other = try TempDir()
        let head = try f.shell("git rev-parse HEAD")
        let store = f.store
        let plain = ReviewLoopConfig(executor: "a", reviewer: "b", workingDirectory: f.repo.url.path, task: "t")
        let unrelated = ReviewLoopConfig(executor: "a", reviewer: "b", workingDirectory: other.url.path, task: "t")
        try store.save(RunRecord(runId: "1-plain", workflow: "review-loop", config: plain, startedAt: Date(timeIntervalSince1970: 1)))
        try store.save(RunRecord(runId: "2-other", workflow: "review-loop", config: unrelated, startedAt: Date(timeIntervalSince1970: 2)))

        func task(_ runId: String, _ folder: String, finished: Bool = true, commit: String? = nil) throws {
            let worktree = f.scratch.file("worktrees/o7/\(folder)").path
            let config = ReviewLoopConfig(executor: "a", reviewer: "b", workingDirectory: worktree, task: "t")
            let task = folder.replacingOccurrences(of: "-fix", with: "")
            try store.save(RunRecord(
                runId: runId, workflow: "review-loop", config: config, startedAt: Date(timeIntervalSince1970: 3),
                finishedAt: finished ? Date(timeIntervalSince1970: 4) : nil, outcome: finished ? .approved : nil,
                rounds: 1, branch: "notchestra/orq-o7-\(task)", baseCommit: commit ?? head
            ))
        }
        try task("3-t1", "t1")
        try task("4-t1fix", "t1-fix")
        try task("5-open", "t2", finished: false)
        try task("6-lost", "t3", commit: "0000000000000000000000000000000000000000")
        let before = try Data(contentsOf: store.directory(for: "3-t1").appendingPathComponent("run.json"))

        let records = Dictionary(uniqueKeysWithValues: store.list().map { ($0.runId, $0) })
        #expect(records["3-t1"]?.orchestra == RunOrigin(orchestraId: "o7", taskId: "t1", projectPath: f.repo.url.path))
        #expect(records["4-t1fix"]?.orchestra?.taskId == "t1")
        #expect(records["5-open"]?.orchestra?.taskId == "t2")
        #expect(records["6-lost"]?.orchestra == nil)
        #expect(records["1-plain"]?.orchestra == nil)
        #expect(RunHistory.groupByProject(Array(records.values)).map(\.name).sorted()
            == [other.url.lastPathComponent, f.repo.url.lastPathComponent, "t3"].sorted())

        // Closed runs keep the origin on disk; the rest of run.json is the same.
        #expect(try store.record(runId: "3-t1").orchestra?.projectPath == f.repo.url.path)
        #expect(try store.record(runId: "5-open").orchestra == nil)
        var json = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: store.directory(for: "3-t1").appendingPathComponent("run.json"))) as? [String: Any])
        json["orchestra"] = nil
        let original = try #require(try JSONSerialization.jsonObject(with: before) as? [String: Any])
        #expect(NSDictionary(dictionary: json) == NSDictionary(dictionary: original))
    }
}
