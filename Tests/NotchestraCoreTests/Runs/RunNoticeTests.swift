import Foundation
import Testing
@testable import NotchestraCore

@Suite struct RunNoticeTests {
    private func detail(_ events: [RunEvent]) -> RunDetail {
        var detail = RunDetail()
        for event in events { detail.apply(event) }
        return detail
    }

    private let rejected = Verdict(approved: false, summary: "Missing tests", issues: [.init(severity: .high, description: "x")])
    private let approved = Verdict(approved: true, summary: "Ok", issues: [])
    private let denial = PermissionDenial(tool: "Bash", detail: "python3 x.py")

    private var twoRounds: [RunEvent] {
        [
            .runStarted(runId: "r", workflow: "review-loop"),
            .roundStarted(round: 1, maxRounds: 3),
            .agentStarted(agentId: "kiro", role: .executor),
            .agentFinished(agentId: "kiro", exitCode: 0, duration: .seconds(1)),
            .warning(.noChanges(round: 1)),
            .agentStarted(agentId: "claude", role: .reviewer),
            .agentFinished(agentId: "claude", exitCode: 0, duration: .seconds(1)),
            .verdict(round: 1, rejected),
            .roundStarted(round: 2, maxRounds: 3),
            .agentStarted(agentId: "kiro", role: .executor),
            .agentFinished(agentId: "kiro", exitCode: 0, duration: .seconds(1)),
            .agentStarted(agentId: "claude", role: .reviewer),
            .warning(.permissionDenied(agentId: "claude", role: .reviewer, round: 2, denials: [denial])),
            .agentFinished(agentId: "claude", exitCode: 0, duration: .seconds(1)),
            .verdict(round: 2, approved),
            .runFinished(.approved),
        ]
    }

    @Test func noticesAreFilteredByRound() {
        let d = detail(twoRounds)
        #expect(d.notices().map(\.kind) == [
            .noChanges, .permissionDenied(agentId: "claude", role: .reviewer, denials: [denial]),
        ])
        #expect(d.notices(round: 1).map(\.kind) == [.noChanges])
        #expect(d.notices(round: 2).map(\.round) == [2])
        #expect(d.notices(round: 3).isEmpty)
        #expect(d.notices().allSatisfy { $0.severity == .warning })
        #expect(d.failureReason == nil)
    }

    @Test func verdictOfARoundOrTheLastOne() {
        let d = detail(twoRounds)
        #expect(d.verdict()?.round == 2)
        #expect(d.verdict()?.verdict == approved)
        #expect(d.verdict(round: 1)?.verdict == rejected)
        #expect(d.verdict(round: 3) == nil)
    }

    @Test func agentFailureIsAnErrorNoticeOfItsRound() {
        var d = detail(Array(twoRounds.prefix(4)) + [.runFinished(.executorFailed)])
        #expect(d.failureReason == "The executor failed.")
        d.setDetail("Executor 'kiro' exited with code 1 in round 1: boom")
        let notice = d.notices().last
        #expect(notice?.kind == .failure("Executor 'kiro' exited with code 1 in round 1: boom"))
        #expect(notice?.severity == .error)
        #expect(notice?.round == 1)
        #expect(d.notices(round: 2).isEmpty)
    }

    @Test func failureBeforeTheFirstRoundShowsInEveryRound() {
        var d = RunDetail()
        d.start()
        d.fail("Repository has uncommitted changes")
        #expect(d.notices(round: 4).map(\.kind) == [.failure("Repository has uncommitted changes")])
        #expect(d.notices(round: 4).first?.round == nil)
    }

    @Test func rejectionAndCancelAreNotFailures() {
        #expect(detail(Array(twoRounds.prefix(8)) + [.runFinished(.maxRoundsReached)]).failureReason == nil)
        #expect(detail(Array(twoRounds.prefix(3)) + [.runFinished(.cancelled)]).failureReason == nil)
    }

    @Test func maxRoundsFallsBackToTheRecord() {
        let config = ReviewLoopConfig(executor: "kiro", reviewer: "claude", maxRounds: 4, workingDirectory: "/tmp/x", task: "t")
        let record = RunRecord(runId: "r", workflow: "review-loop", config: config, startedAt: Date())
        #expect(RunDetail(record: record).maxRounds == 4)
        #expect(detail(twoRounds).maxRounds == 3)
    }
}
