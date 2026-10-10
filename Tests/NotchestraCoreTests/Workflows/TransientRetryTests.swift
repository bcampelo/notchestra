import Foundation
import Testing
@testable import NotchestraCore

/// A service error of the agent CLI ("dispatch failure", "overloaded") repeats the same call after
/// a wait, up to 2 times, without a new round.
@Suite struct TransientRetryTests {
    private let fast = TransientRetry(maxRetries: 2, delay: .milliseconds(20))

    private func run(
        _ f: ReviewLoopFixture, _ catalog: AgentCatalog, retry: TransientRetry, maxRounds: Int = 3
    ) async throws -> [RunEvent] {
        let context = RunContext(
            runId: "20261009-230000-tran", agents: catalog, runner: TestSupport.runner(), store: f.store, transientRetry: retry
        )
        var events: [RunEvent] = []
        for try await event in ReviewLoop(config: f.config(maxRounds: maxRounds)).run(context: context) { events.append(event) }
        return events
    }

    private func transient(_ f: ReviewLoopFixture, fails: Int, message: String? = nil, name: String) -> [String: String] {
        var env = ["FAKE_TRANSIENT_FAILS": "\(fails)", "FAKE_TRANSIENT_STATE": f.scratch.file(name).path]
        if let message { env["FAKE_TRANSIENT_MESSAGE"] = message }
        return env
    }

    private func retries(_ events: [RunEvent]) -> [(String, AgentRole, Int, Int)] {
        events.compactMap { event in
            if case .warning(.agentRetried(let id, let role, let round, let attempt, _)) = event { (id, role, round, attempt) } else { nil }
        }
    }

    @Test func patternsMatchServiceErrorsOnly() {
        #expect(TransientAgentError.match("error: dispatch failure") == "dispatch failure")
        #expect(TransientAgentError.match("API Error: 529 Overloaded") == "overloaded")
        #expect(TransientAgentError.match("Internal error. Please try again") == "internal error")
        #expect(TransientAgentError.match("429 Too Many Requests: rate limit reached") == "rate limit")
        #expect(TransientAgentError.match("read ECONNRESET") == "econnreset")
        #expect(TransientAgentError.match("Failed to authenticate. API Error: 401") == nil)
        #expect(TransientAgentError.match("not logged in") == nil)
        // Only failed results, and only what they printed last.
        let ok = AgentResult(exitCode: 0, text: "rate limit handling added", rawOutput: "", duration: .zero)
        #expect(TransientAgentError.match(ok) == nil)
        let failed = AgentResult(exitCode: 1, text: "", rawOutput: "", duration: .zero, stderr: "boom\nerror: dispatch failure\n")
        #expect(TransientAgentError.match(failed) == "dispatch failure")
        let old = (["the log said internal error"] + Array(repeating: "line", count: 10)).joined(separator: "\n")
        let quoted = AgentResult(exitCode: 1, text: old, rawOutput: old, duration: .zero, failureMessage: "line")
        #expect(TransientAgentError.match(quoted) == nil)
    }

    @Test func executorServiceErrorRunsAgainInTheSameRound() async throws {
        let f = try ReviewLoopFixture()
        let catalog = f.catalog(executorEnv: transient(f, fails: 2, name: "exec-transient"))
        let events = try await run(f, catalog, retry: fast)
        #expect(events.last == .runFinished(.approved))
        #expect(events.filter { if case .roundStarted = $0 { true } else { false } }.count == 1)
        let found = retries(events)
        #expect(found.count == 2)
        #expect(found.map(\.3) == [2, 3])
        #expect(found.allSatisfy { $0.0 == "exec" && $0.1 == .executor && $0.2 == 1 })
        // The reason is what the CLI said.
        let reason = events.compactMap { if case .warning(.agentRetried(_, _, _, _, let r)) = $0 { r } else { nil } }.first
        #expect(reason == "error: dispatch failure")
        // Three executor calls, the last one did the work.
        #expect(events.filter { if case .agentStarted("exec", .executor) = $0 { true } else { false } }.count == 3)
        #expect(try f.shell("cat fake-output.txt") == "line 1")
        // The warning is in the run's notices and survives the disk.
        let detail = try f.store.detail(runId: "20261009-230000-tran")
        #expect(detail.notices(round: 1).contains { if case .agentRetried("exec", .executor, 2, _) = $0.kind { true } else { false } })
    }

    @Test func givesUpAfterTwoRetries() async throws {
        let f = try ReviewLoopFixture()
        let catalog = f.catalog(executorEnv: transient(f, fails: 5, message: "Overloaded", name: "exec-transient"))
        let events = try await run(f, catalog, retry: fast)
        #expect(events.last == .runFinished(.executorFailed))
        #expect(retries(events).count == 2)
        #expect(events.filter { if case .agentStarted("exec", .executor) = $0 { true } else { false } }.count == 3)
        let record = try f.store.record(runId: "20261009-230000-tran")
        #expect(record.detail?.contains("Overloaded") == true)
    }

    @Test func reviewerServiceErrorRunsAgainWithoutCountingARound() async throws {
        let f = try ReviewLoopFixture()
        let catalog = f.catalog(reviewerEnv: transient(f, fails: 1, message: "rate limit exceeded", name: "rev-transient"))
        let events = try await run(f, catalog, retry: fast)
        #expect(events.last == .runFinished(.approved))
        #expect(retries(events).map { "\($0.0) \($0.1) \($0.2) \($0.3)" } == ["rev reviewer 1 2"])
        #expect(events.filter { if case .roundStarted = $0 { true } else { false } }.count == 1)
        // The fake reviewer's own counter only saw the call that answered.
        #expect(f.reviewerCalls == 1)
    }

    @Test func otherFailuresAreNotRepeated() async throws {
        let f = try ReviewLoopFixture()
        let catalog = f.catalog(reviewerEnv: ["FAKE_ERROR_MESSAGE": "not logged in", "FAKE_EXIT_CODE": "4"])
        let events = try await run(f, catalog, retry: fast)
        #expect(events.last == .runFinished(.reviewerFailed))
        #expect(retries(events).isEmpty)
        #expect(f.reviewerCalls == 1)
    }

    @Test func neverMeansOneCall() async throws {
        let f = try ReviewLoopFixture()
        let catalog = f.catalog(executorEnv: transient(f, fails: 1, name: "exec-transient"))
        let events = try await run(f, catalog, retry: .never)
        #expect(events.last == .runFinished(.executorFailed))
        #expect(retries(events).isEmpty)
        #expect(TransientRetry.standard == TransientRetry(maxRetries: 2, delay: .seconds(60)))
    }

    @Test func warningsRoundTripThroughJSON() throws {
        for warning in [
            RunWarning.agentRetried(agentId: "kiro", role: .executor, round: 2, attempt: 3, reason: "dispatch failure"),
            .reviewerChangedIgnoredFiles(agentId: "claude", round: 1, changes: [.init(path: "Package.resolved", kind: .modified)]),
        ] {
            let data = try JSONEncoder().encode(warning)
            #expect(try JSONDecoder().decode(RunWarning.self, from: data) == warning)
        }
    }
}
