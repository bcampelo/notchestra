import Foundation
import Testing
@testable import NotchestraCore

@Suite struct TaskTerminalTests {
    private let target = TaskTerminalTarget(orchestraId: "o1", taskId: "t3")

    @Test func followsTheLastRunOfTheTask() {
        var state = OrchestraState()
        #expect(target.runId(state: state) == nil)
        state.apply(.started(orchestraId: "o1", request: "r", directory: "/p"))
        state.apply(.taskStarted(taskId: "t3", runId: "run-1", executor: "a", reviewer: "b", attempt: 1, purpose: .work))
        #expect(target.runId(state: state) == "run-1")
        // A retry with another agent: the window moves to the new run.
        state.apply(.taskStarted(taskId: "t3", runId: "run-2", executor: "c", reviewer: "b", attempt: 2, purpose: .work))
        #expect(target.runId(state: state) == "run-2")
    }

    @Test func fallsBackToTheRecordOnDisk() {
        var record = OrchestraRecord(orchestraId: "o1", config: OrchestraConfig(request: "r", workingDirectory: "/p"), startedAt: Date())
        record.tasks = ["t3": .init(status: .merged, runIds: ["old", "new"])]
        #expect(target.runId(state: nil, record: record) == "new")
        #expect(target.runId(state: OrchestraState(), record: record) == "new")
        #expect(TaskTerminalTarget(orchestraId: "o1", taskId: "t9").runId(state: nil, record: record) == nil)
    }

    @Test func titleHasTheLabelAndTheTitle() {
        #expect(target.title(task: ScoreTask(id: "t3", title: " Telas de login ", role: "UI")) == "T3 · UI · Telas de login")
        #expect(target.title(task: ScoreTask(id: "t3", title: "")) == "T3")
        #expect(target.title(task: nil) == "T3")
    }

    @Test func targetsOfTheSameTaskAreEqualAndCodable() throws {
        #expect(target == TaskTerminalTarget(orchestraId: "o1", taskId: "t3"))
        #expect(target != TaskTerminalTarget(orchestraId: "o2", taskId: "t3"))
        let data = try JSONEncoder().encode(target)
        #expect(try JSONDecoder().decode(TaskTerminalTarget.self, from: data) == target)
    }

    // MARK: Abrir no Terminal

    @Test func shellQuoteSurvivesQuotesAndSpaces() throws {
        #expect(TailCommand.shellQuote("a b") == "'a b'")
        #expect(TailCommand.shellQuote("it's") == #"'it'\''s'"#)
        let tricky = "T3 · it's $(rm -rf ~) `x` \"y\""
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", "printf %s \(TailCommand.shellQuote(tricky))"]
        let pipe = Pipe()
        process.standardOutput = pipe
        try process.run()
        process.waitUntilExit()
        #expect(String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self) == tricky)
    }

    @Test func scriptFollowsTheLogAndIsExecutable() throws {
        let dir = try TempDir()
        let log = dir.url.appendingPathComponent("run dir/output.log")
        try FileManager.default.createDirectory(at: log.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("line\n".utf8).write(to: log)
        let script = TailCommand.script(log: log, title: "T3 · UI")
        #expect(script.hasPrefix("#!/bin/sh\n"))
        #expect(script.contains("exec tail -n +1 -f '\(log.path)'"))
        let url = try TailCommand.write(log: log, title: "T3 · UI")
        #expect(url.lastPathComponent == "follow.command")
        #expect(url.deletingLastPathComponent().path == log.deletingLastPathComponent().path)
        #expect(FileManager.default.isExecutableFile(atPath: url.path))
        // Valid shell.
        let check = Process()
        check.executableURL = URL(fileURLWithPath: "/bin/sh")
        check.arguments = ["-n", url.path]
        try check.run()
        check.waitUntilExit()
        #expect(check.terminationStatus == 0)
    }
}
