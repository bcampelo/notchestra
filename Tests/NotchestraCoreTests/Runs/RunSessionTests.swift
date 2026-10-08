import Foundation
import Testing
@testable import NotchestraCore

@Suite struct RunSessionTests {
    private func collect(_ session: RunSession, onEvent: (RunEvent) -> Void = { _ in }) async -> [RunSession.Update] {
        var updates: [RunSession.Update] = []
        for await update in session.start() {
            updates.append(update)
            if case .event(let event) = update { onEvent(event) }
        }
        return updates
    }

    private func fold(_ updates: [RunSession.Update]) -> RunState {
        var state = RunState()
        state.start()
        for update in updates {
            switch update {
            case .event(let event): state.apply(event)
            case .detail(let detail): state.setDetail(detail)
            case .failed(let message): state.fail(message)
            }
        }
        return state
    }

    @Test func approvedRunEndsWithTheDetail() async throws {
        let f = try ReviewLoopFixture()
        let session = RunSession(workflow: ReviewLoop(config: f.config()), context: f.context(f.catalog()))
        let updates = await collect(session)

        #expect(updates.last == .detail("Approved in round 1: All criteria met."))
        let state = fold(updates)
        #expect(state.outcome == .approved)
        #expect(state.detail == "Approved in round 1: All criteria met.")
    }

    @Test func preconditionFailureIsReportedAsFailed() async throws {
        let f = try ReviewLoopFixture()
        try f.shell("echo dirty > dirty.txt")
        let session = RunSession(workflow: ReviewLoop(config: f.config()), context: f.context(f.catalog()))
        let updates = await collect(session)

        #expect(updates.count == 1)
        guard case .failed(let message) = updates.first else {
            Issue.record("expected .failed, got \(updates)")
            return
        }
        #expect(message.contains("uncommitted changes"))
        #expect(fold(updates).phase == .failed(message))
    }

    @Test func cancelStopsTheAgentAndEndsAsCancelled() async throws {
        let f = try ReviewLoopFixture()
        let pidFile = f.scratch.file("pid")
        let catalog = f.catalog(
            executorScript: "fake-slow.sh",
            executorEnv: ["FAKE_SLEEP": "30", "FAKE_PID_FILE": pidFile.path],
            executorTimeout: 60
        )
        let session = RunSession(workflow: ReviewLoop(config: f.config()), context: f.context(catalog))
        let start = ContinuousClock.now
        let updates = await collect(session) { event in
            if case .agentStarted = event {
                Task {
                    _ = try? await waitForPid(pidFile)
                    session.cancel()
                }
            }
        }

        #expect(ContinuousClock.now - start < .seconds(10))
        let state = fold(updates)
        #expect(state.outcome == .cancelled)
        #expect(state.detail == "Run was cancelled.")
        let pid = try await waitForPid(pidFile)
        #expect(try await waitUntil(timeout: .seconds(3)) { !TestSupport.isAlive(pid) })
    }

    @Test func cancelBeforeStartEndsAsCancelled() async throws {
        let f = try ReviewLoopFixture()
        let session = RunSession(workflow: ReviewLoop(config: f.config()), context: f.context(f.catalog()))
        session.cancel()
        let updates = await collect(session)
        #expect(fold(updates).outcome == .cancelled)
        #expect(f.reviewerCalls == 0)
    }
}
