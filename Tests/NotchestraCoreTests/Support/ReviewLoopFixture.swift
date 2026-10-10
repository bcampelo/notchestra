import Foundation
@testable import NotchestraCore

/// A temporary git repository plus a separate scratch folder for fake agent state and run logs.
final class ReviewLoopFixture {
    let repo: TempDir
    let scratch: TempDir
    let store: RunStore

    init(git: Bool = true) throws {
        repo = try TempDir()
        scratch = try TempDir()
        store = RunStore(root: scratch.url.appendingPathComponent("runs"))
        if git {
            try shell("git init -q -b main && git config user.name Test && git config user.email test@example.com"
                + " && echo hello > README.md && git add -A && git commit -q -m init")
        }
    }

    var reviewerState: String { scratch.file("reviewer-state").path }

    /// Number of times the fake reviewer was called.
    var reviewerCalls: Int {
        (try? String(contentsOf: scratch.file("reviewer-state"), encoding: .utf8))
            .flatMap { Int($0.trimmingCharacters(in: .whitespacesAndNewlines)) } ?? 0
    }

    func catalog(
        executorScript: String = "fake-executor.sh",
        executorEnv: [String: String] = [:],
        executorTimeout: Int = 10,
        reviewerScript: String = "fake-reviewer.sh",
        reviewerEnv: [String: String] = [:],
        reviewerOutput: OutputSpec = .text,
        reviewerTimeout: Int = 10
    ) -> AgentCatalog {
        AgentCatalog(agents: [
            TestSupport.agent(id: "exec", script: executorScript, timeout: executorTimeout, env: executorEnv),
            TestSupport.agent(
                id: "rev", script: reviewerScript, output: reviewerOutput, timeout: reviewerTimeout,
                env: ["FAKE_STATE_FILE": reviewerState].merging(reviewerEnv) { $1 }
            ),
        ])
    }

    func config(maxRounds: Int = 5, gitCheckpoints: Bool = true) -> ReviewLoopConfig {
        ReviewLoopConfig(
            executor: "exec", reviewer: "rev", maxRounds: maxRounds, workingDirectory: repo.url.path,
            task: "Add a line to fake-output.txt", acceptanceCriteria: ["File exists", "Tests pass"],
            gitCheckpoints: gitCheckpoints
        )
    }

    func context(_ catalog: AgentCatalog, runId: String = "20261007-120000-test") -> RunContext {
        RunContext(runId: runId, agents: catalog, runner: TestSupport.runner(), store: store)
    }

    /// Runs the loop to the end and returns every event.
    func run(_ config: ReviewLoopConfig, _ catalog: AgentCatalog) async throws -> [RunEvent] {
        var events: [RunEvent] = []
        for try await event in ReviewLoop(config: config).run(context: context(catalog)) {
            events.append(event)
        }
        return events
    }

    @discardableResult
    func shell(_ command: String) throws -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", command]
        process.currentDirectoryURL = repo.url
        process.standardInput = FileHandle.nullDevice
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        try process.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        let output = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        guard process.terminationStatus == 0 else {
            throw NSError(domain: "shell", code: Int(process.terminationStatus), userInfo: [NSLocalizedDescriptionKey: output])
        }
        return output
    }
}

extension RunEvent {
    /// Events without live output and durations, to compare sequences.
    var skeleton: String? {
        switch self {
        case .runStarted(_, let workflow): "runStarted(\(workflow))"
        case .roundStarted(let round, let max): "round \(round)/\(max)"
        case .agentStarted(let id, let role): "start \(id) \(role.rawValue)"
        case .agentOutput, .agentUsage: nil
        case .agentFinished(let id, let code, _): "finish \(id) \(code)"
        case .verdict(let round, let verdict): "verdict \(round) \(verdict.approved ? "approved" : "rejected")"
        case .warning(.noChanges(let round)): "no changes \(round)"
        case .warning(.permissionDenied(let id, _, let round, let denials)): "denied \(id) \(round) \(denials.count)"
        case .warning(.reviewerChangedFiles(let id, let round, let changes, _, _)): "changed \(id) \(round) \(changes.count)"
        case .warning(.reviewerChangedIgnoredFiles(let id, let round, let changes)): "changed ignored \(id) \(round) \(changes.count)"
        case .warning(.agentRetried(let id, _, let round, let attempt, _)): "retry \(id) \(round) \(attempt)"
        case .runFinished(let outcome): "finished \(outcome.rawValue)"
        }
    }
}

extension Array where Element == RunEvent {
    var skeleton: [String] { compactMap(\.skeleton) }
}
