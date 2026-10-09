import Foundation
import Testing
@testable import NotchestraCore

@Suite struct ReviewLoopTests {
    // MARK: Outcomes

    @Test func approvesInRoundTwo() async throws {
        let f = try ReviewLoopFixture()
        let events = try await f.run(f.config(), f.catalog(reviewerEnv: ["FAKE_APPROVE_AT": "2"]))

        #expect(events.skeleton == [
            "runStarted(review-loop)",
            "round 1/5", "start exec executor", "finish exec 0", "start rev reviewer", "finish rev 0", "verdict 1 rejected",
            "round 2/5", "start exec executor", "finish exec 0", "start rev reviewer", "finish rev 0", "verdict 2 approved",
            "finished approved",
        ])
        #expect(events.contains(.agentOutput(agentId: "exec", line: "Changed fake-output.txt.")))

        // Executor really changed the repository twice.
        #expect(try String(contentsOf: f.repo.file("fake-output.txt"), encoding: .utf8) == "line 1\nline 2\n")

        // Git checkpoints: own branch, one commit per round on top of the base.
        let runId = "20261007-120000-test"
        #expect(try f.shell("git branch --show-current") == "notchestra/\(runId)")
        #expect(try f.shell("git log --format=%s") == "notchestra: round 2\nnotchestra: round 1\ninit")
        #expect(try f.shell("git status --porcelain").isEmpty)

        // Run record.
        let record = try f.store.record(runId: runId)
        #expect(record.outcome == .approved)
        #expect(record.rounds == 2)
        #expect(record.branch == "notchestra/\(runId)")
        #expect(record.baseCommit == (try f.shell("git rev-parse main")))
        #expect(record.config.workingDirectory == f.repo.url.path)
        #expect(record.finishedAt != nil)
        #expect(record.detail == "Approved in round 2: All criteria met.")
    }

    @Test func persistsRoundFilesAndEvents() async throws {
        let f = try ReviewLoopFixture()
        let events = try await f.run(f.config(), f.catalog(reviewerEnv: ["FAKE_APPROVE_AT": "2"]))
        let runId = "20261007-120000-test"

        for round in [1, 2] {
            let dir = f.store.roundDirectory(for: runId, round: round)
            for file in ["executor-prompt.md", "executor-output.txt", "reviewer-prompt.md", "reviewer-output.txt", "verdict.json"] {
                #expect(FileManager.default.fileExists(atPath: dir.appendingPathComponent(file).path), "round \(round) \(file)")
            }
        }
        #expect(f.store.verdict(runId: runId, round: 1)?.approved == false)
        #expect(f.store.verdict(runId: runId, round: 2)?.approved == true)

        let stored = try f.store.events(runId: runId).map(\.event)
        #expect(stored.skeleton == events.skeleton)
        #expect(stored.count == events.count, "live output lines are also stored")

        // Round 2 prompt carries the feedback from round 1; reviewer prompt has the base commit.
        let prompt2 = try String(contentsOf: f.store.roundDirectory(for: runId, round: 2).appendingPathComponent("executor-prompt.md"), encoding: .utf8)
        #expect(prompt2.contains("A reviewer rejected the previous attempt (round 1)."))
        #expect(prompt2.contains("Summary: Attempt 1 is incomplete."))
        #expect(prompt2.contains("- [high] Missing empty list handling (Sources/X.swift)"))
        let reviewerPrompt = try String(contentsOf: f.store.roundDirectory(for: runId, round: 1).appendingPathComponent("reviewer-prompt.md"), encoding: .utf8)
        #expect(reviewerPrompt.contains("changes since commit \(try f.shell("git rev-parse main"))"))
    }

    @Test func reachesMaxRounds() async throws {
        let f = try ReviewLoopFixture()
        let events = try await f.run(f.config(maxRounds: 3), f.catalog(reviewerEnv: ["FAKE_APPROVE_AT": "0"]))

        #expect(events.last == .runFinished(.maxRoundsReached))
        #expect(events.skeleton.filter { $0.hasPrefix("verdict") } == ["verdict 1 rejected", "verdict 2 rejected", "verdict 3 rejected"])
        #expect(f.reviewerCalls == 3)
        #expect(try f.shell("git rev-list --count HEAD") == "4")
        let record = try f.store.record(runId: "20261007-120000-test")
        #expect(record.outcome == .maxRoundsReached)
        #expect(record.rounds == 3)
    }

    @Test func invalidVerdictAfterOneRetry() async throws {
        let f = try ReviewLoopFixture()
        let catalog = f.catalog(reviewerScript: "fake-broken-reviewer.sh")
        let events = try await f.run(f.config(), catalog)

        #expect(events.skeleton == [
            "runStarted(review-loop)", "round 1/5",
            "start exec executor", "finish exec 0",
            "start rev reviewer", "finish rev 0",
            "start rev reviewer", "finish rev 0",
            "finished invalidVerdict",
        ])
        let dir = f.store.roundDirectory(for: "20261007-120000-test", round: 1)
        let retryPrompt = try String(contentsOf: dir.appendingPathComponent("reviewer-retry-prompt.md"), encoding: .utf8)
        #expect(retryPrompt.contains("did not end with a valid NOTCHESTRA_VERDICT block"))
        #expect(FileManager.default.fileExists(atPath: dir.appendingPathComponent("reviewer-retry-output.txt").path))
        #expect(!FileManager.default.fileExists(atPath: dir.appendingPathComponent("verdict.json").path))
    }

    @Test func retryWithValidVerdictContinues() async throws {
        let f = try ReviewLoopFixture()
        let catalog = f.catalog(reviewerEnv: ["FAKE_BROKEN_CALLS": "1", "FAKE_APPROVE_AT": "1"])
        let events = try await f.run(f.config(), catalog)
        #expect(events.last == .runFinished(.approved))
        #expect(f.reviewerCalls == 2)
    }

    @Test func extractsVerdictFromJSONReviewer() async throws {
        let f = try ReviewLoopFixture()
        let catalog = f.catalog(reviewerEnv: ["FAKE_OUTPUT_JSON": "1"], reviewerOutput: .json(textPath: "result"))
        let events = try await f.run(f.config(), catalog)
        #expect(events.last == .runFinished(.approved))
        let dir = f.store.roundDirectory(for: "20261007-120000-test", round: 1)
        #expect(FileManager.default.fileExists(atPath: dir.appendingPathComponent("reviewer-raw-output.txt").path))
    }

    @Test func jsonAgentOutputIsTheExtractedText() async throws {
        let f = try ReviewLoopFixture()
        let catalog = f.catalog(reviewerEnv: ["FAKE_OUTPUT_JSON": "1"], reviewerOutput: .json(textPath: "result"))
        let events = try await f.run(f.config(), catalog)

        let lines = events.compactMap { event -> String? in
            if case .agentOutput("rev", let line, _, _) = event { line } else { nil }
        }
        #expect(lines.first == "Looks good to me.")
        #expect(lines.contains("NOTCHESTRA_VERDICT>>>"))
        #expect(!lines.contains { $0.contains(#""result""#) }, "raw JSON must not reach the event stream")
        // Extracted lines come before the agent finishes.
        let lastOutput = try #require(events.lastIndex { if case .agentOutput("rev", _, _, _) = $0 { true } else { false } })
        let finished = try #require(events.firstIndex { if case .agentFinished("rev", _, _) = $0 { true } else { false } })
        #expect(lastOutput < finished)
    }

    // MARK: Warnings

    @Test func roundWithoutChangesIsAWarning() async throws {
        let f = try ReviewLoopFixture()
        let catalog = f.catalog(executorEnv: ["FAKE_NO_CHANGES": "1"], reviewerEnv: ["FAKE_APPROVE_AT": "1"])
        let events = try await f.run(f.config(), catalog)
        #expect(events.skeleton == [
            "runStarted(review-loop)",
            "round 1/5", "start exec executor", "finish exec 0", "no changes 1",
            "start rev reviewer", "finish rev 0", "verdict 1 approved",
            "finished approved",
        ])
    }

    @Test func roundWithChangesHasNoWarning() async throws {
        let f = try ReviewLoopFixture()
        let events = try await f.run(f.config(), f.catalog())
        #expect(!events.contains { if case .warning = $0 { true } else { false } })
    }

    @Test func refusedToolCallsOfAJSONAgentAreAWarning() async throws {
        let f = try ReviewLoopFixture()
        let catalog = f.catalog(
            reviewerEnv: ["FAKE_OUTPUT_JSON": "1", "FAKE_DENIALS": "1"],
            reviewerOutput: .json(textPath: "result", permissionDenialsPath: "permission_denials")
        )
        let events = try await f.run(f.config(), catalog)
        #expect(events.last == .runFinished(.approved))
        #expect(events.contains(.warning(.permissionDenied(
            agentId: "rev", role: .reviewer, round: 1,
            denials: [PermissionDenial(tool: "Bash", detail: "python3 app.py")]
        ))))
        // Stored too, so past runs show it.
        let stored = try f.store.events(runId: "20261007-120000-test").map(\.event)
        #expect(stored.skeleton.contains("denied rev 1 1"))
    }

    @Test func stderrLinesAreMarkedInTheEvents() async throws {
        let f = try ReviewLoopFixture()
        let events = try await f.run(f.config(), f.catalog())
        #expect(events.contains(.agentOutput(agentId: "exec", line: "fake-executor: working", stream: .stderr)))
    }

    @Test func jsonReviewerFailureShowsTheReason() async throws {
        let f = try ReviewLoopFixture()
        let catalog = f.catalog(
            reviewerEnv: ["FAKE_OUTPUT_JSON": "1", "FAKE_ERROR_MESSAGE": "Failed to authenticate. API Error: 401"],
            reviewerOutput: .json(textPath: "result", errorPath: "is_error")
        )
        let events = try await f.run(f.config(), catalog)
        #expect(events.last == .runFinished(.reviewerFailed))
        #expect(f.reviewerCalls == 1, "an agent failure is not retried like a bad verdict")
        #expect(try f.store.record(runId: "20261007-120000-test").detail
            == "Reviewer 'rev' exited with code 1 in round 1: Failed to authenticate. API Error: 401")
    }

    @Test func jsonErrorFlagFailsEvenWithExitZero() async throws {
        let f = try ReviewLoopFixture()
        let catalog = f.catalog(
            reviewerEnv: ["FAKE_OUTPUT_JSON": "1", "FAKE_ERROR_MESSAGE": "Session expired", "FAKE_EXIT_CODE": "0"],
            reviewerOutput: .json(textPath: "result", errorPath: "is_error")
        )
        let events = try await f.run(f.config(), catalog)
        #expect(events.last == .runFinished(.reviewerFailed))
        #expect(try f.store.record(runId: "20261007-120000-test").detail
            == "Reviewer 'rev' reported an error in round 1: Session expired")
    }

    @Test func textReviewerFailureUsesLastStderrLine() async throws {
        let f = try ReviewLoopFixture()
        let catalog = f.catalog(reviewerEnv: ["FAKE_ERROR_MESSAGE": "not logged in", "FAKE_EXIT_CODE": "4"])
        let events = try await f.run(f.config(), catalog)
        #expect(events.last == .runFinished(.reviewerFailed))
        #expect(try f.store.record(runId: "20261007-120000-test").detail
            == "Reviewer 'rev' exited with code 4 in round 1: not logged in")
    }

    @Test func executorNonZeroExitStopsRun() async throws {
        let f = try ReviewLoopFixture()
        let events = try await f.run(f.config(), f.catalog(executorEnv: ["FAKE_EXIT_CODE": "2"]))

        #expect(events.skeleton == [
            "runStarted(review-loop)", "round 1/5", "start exec executor", "finish exec 2", "finished executorFailed",
        ])
        #expect(f.reviewerCalls == 0)
        let record = try f.store.record(runId: "20261007-120000-test")
        #expect(record.detail == "Executor 'exec' exited with code 2 in round 1: fake-executor: working")
        #expect(try f.shell("git rev-list --count HEAD") == "1", "no checkpoint for a failed round")
    }

    @Test func executorTimeoutStopsRun() async throws {
        let f = try ReviewLoopFixture()
        let catalog = f.catalog(executorScript: "fake-slow.sh", executorEnv: ["FAKE_SLEEP": "30"], executorTimeout: 1)
        let start = ContinuousClock.now
        let events = try await f.run(f.config(), catalog)

        #expect(ContinuousClock.now - start < .seconds(5))
        #expect(events.last == .runFinished(.executorFailed))
        #expect(!events.contains { if case .agentFinished = $0 { true } else { false } })
        let record = try f.store.record(runId: "20261007-120000-test")
        #expect(record.detail == "Executor 'exec' timed out after 1 s in round 1.")
        let partial = try String(contentsOf: f.store.roundDirectory(for: record.runId, round: 1).appendingPathComponent("executor-output.txt"), encoding: .utf8)
        #expect(partial.contains("fake-slow: sleeping"))
    }

    @Test func reviewerTimeoutIsReviewerFailed() async throws {
        let f = try ReviewLoopFixture()
        let catalog = f.catalog(reviewerScript: "fake-slow.sh", reviewerEnv: ["FAKE_SLEEP": "30"], reviewerTimeout: 1)
        let events = try await f.run(f.config(), catalog)
        #expect(events.last == .runFinished(.reviewerFailed))
        #expect(try f.store.record(runId: "20261007-120000-test").detail == "Reviewer 'rev' timed out after 1 s in round 1.")
    }

    @Test func missingExecutableIsExecutorFailed() async throws {
        let f = try ReviewLoopFixture()
        let catalog = AgentCatalog(agents: [
            AgentDefinition(id: "exec", name: "x", executable: "no-such-agent-cli", arguments: ["{prompt}"], timeoutSeconds: 5),
            TestSupport.agent(id: "rev", script: "fake-reviewer.sh", env: ["FAKE_STATE_FILE": f.reviewerState]),
        ])
        let events = try await f.run(f.config(), catalog)
        #expect(events.last == .runFinished(.executorFailed))
        #expect(try f.store.record(runId: "20261007-120000-test").detail?.contains("'no-such-agent-cli' not found in PATH") == true)
    }

    @Test func cancellationStopsAgentAndRecordsOutcome() async throws {
        let f = try ReviewLoopFixture()
        let pidFile = f.scratch.file("pid")
        let catalog = f.catalog(
            executorScript: "fake-slow.sh", executorEnv: ["FAKE_SLEEP": "30", "FAKE_PID_FILE": pidFile.path],
            executorTimeout: 60
        )
        let context = f.context(catalog)
        let config = f.config()
        let collected = Collector<RunEvent>()
        let task = Task {
            for try await event in ReviewLoop(config: config).run(context: context) { collected.append(event) }
        }
        let pid = try await waitForPid(pidFile)

        let start = ContinuousClock.now
        task.cancel()
        _ = await task.result
        #expect(ContinuousClock.now - start < .seconds(3))
        #expect(try await waitUntil(timeout: .seconds(3)) { !TestSupport.isAlive(pid) })

        // The stream consumer stopped, but the run is still closed on disk.
        let recorded = try await waitUntilValue({ try? f.store.record(runId: context.runId) }, { $0.outcome != nil })
        let record = try #require(recorded)
        #expect(record.outcome == .cancelled)
        let stored = try f.store.events(runId: context.runId).map(\.event)
        #expect(stored.last == .runFinished(.cancelled))
    }

    @Test func worksWithoutGitCheckpoints() async throws {
        let f = try ReviewLoopFixture(git: false)
        let events = try await f.run(f.config(gitCheckpoints: false), f.catalog())
        #expect(events.last == .runFinished(.approved))
        let record = try f.store.record(runId: "20261007-120000-test")
        #expect(record.branch == nil)
        #expect(record.baseCommit == nil)
        let prompt = try String(contentsOf: f.store.roundDirectory(for: record.runId, round: 1).appendingPathComponent("reviewer-prompt.md"), encoding: .utf8)
        #expect(prompt.contains("Inspect the current state of the files"))
    }

    // MARK: Preconditions

    @Test func dirtyWorkingTreeIsRejectedBeforeStarting() async throws {
        let f = try ReviewLoopFixture()
        try f.shell("echo change >> README.md && echo new > untracked.txt")
        await #expect {
            _ = try await f.run(f.config(), f.catalog())
        } throws: { error in
            guard case .dirtyWorkingTree(_, let files) = error as? ReviewLoopError else { return false }
            return Set(files) == ["README.md", "untracked.txt"]
        }
        #expect(f.store.list().isEmpty, "no run folder for failed preconditions")
        #expect(try f.shell("git branch --show-current") == "main")
    }

    @Test func notAGitRepositoryIsRejected() async throws {
        let f = try ReviewLoopFixture(git: false)
        await #expect(throws: ReviewLoopError.notAGitRepository(f.repo.url.path)) {
            _ = try await f.run(f.config(), f.catalog())
        }
    }

    @Test func repositoryWithoutCommitsIsRejected() async throws {
        let f = try ReviewLoopFixture(git: false)
        try f.shell("git init -q")
        await #expect(throws: ReviewLoopError.noCommits(f.repo.url.path)) {
            _ = try await f.run(f.config(), f.catalog())
        }
    }

    @Test func unknownAgentIsRejected() async throws {
        let f = try ReviewLoopFixture()
        let config = ReviewLoopConfig(executor: "exec", reviewer: "ghost", workingDirectory: f.repo.url.path, task: "x")
        await #expect(throws: ConfigError.unknownAgent("ghost", available: ["exec", "rev"])) {
            _ = try await f.run(config, f.catalog())
        }
    }

    @Test func invalidConfigIsRejected() async throws {
        let f = try ReviewLoopFixture()
        let config = ReviewLoopConfig(executor: "exec", reviewer: "rev", maxRounds: 0, workingDirectory: f.repo.url.path, task: " ")
        await #expect(throws: ReviewLoopError.invalidConfig(["maxRounds must be at least 1.", "task is empty."])) {
            _ = try await f.run(config, f.catalog())
        }
    }

    @Test func missingWorkingDirectoryIsRejected() async throws {
        let f = try ReviewLoopFixture()
        let config = ReviewLoopConfig(executor: "exec", reviewer: "rev", workingDirectory: "/nonexistent/dir", task: "x")
        await #expect(throws: ReviewLoopError.workingDirectoryNotFound("/nonexistent/dir")) {
            _ = try await f.run(config, f.catalog())
        }
    }
}

/// Polls until `produce` returns a value that satisfies `condition`.
func waitUntilValue<T>(
    timeout: Duration = .seconds(5), _ produce: () -> T?, _ condition: (T) -> Bool
) async throws -> T? {
    let deadline = ContinuousClock.now + timeout
    while ContinuousClock.now < deadline {
        if let value = produce(), condition(value) { return value }
        try await Task.sleep(for: .milliseconds(20))
    }
    return produce()
}
