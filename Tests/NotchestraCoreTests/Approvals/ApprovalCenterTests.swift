import Foundation
import Testing
@testable import NotchestraCore

@Suite struct ApprovalCenterTests {
    private func request(_ id: String = "r1") -> ApprovalRequest {
        ApprovalRequest(id: id, kind: .planApproval, title: "Plan ready", options: [
            .init(id: "approve", label: "Approve", role: .primary), .init(id: "cancel", label: "Cancel", role: .destructive),
        ], createdAt: Date(timeIntervalSince1970: 0), context: ["orchestraId": "o1"])
    }

    @Test func firstAnswerWinsAndIsRecorded() async throws {
        let center = ApprovalCenter()
        let waiter = Task { try await center.ask(request()) }
        _ = try await waitUntilAsync { await center.pending.count == 1 }
        let at = Date(timeIntervalSince1970: 100)
        let response = try await center.respond(to: "r1", option: "approve", channel: "island", respondedBy: "breno", at: at)
        #expect(try await waiter.value == response)
        #expect(response.channel == "island")
        #expect(response.respondedBy == "breno")
        #expect(response.respondedAt == at)
        await #expect(throws: ApprovalCenter.RespondError.unknownRequest("r1")) {
            try await center.respond(to: "r1", option: "cancel", channel: "window")
        }
        #expect(await center.pending.isEmpty)
        #expect(await center.resolved.map(\.response.optionId) == ["approve"])
    }

    @Test func unknownOptionIsRefusedAndTheRequestStaysOpen() async throws {
        let center = ApprovalCenter()
        let waiter = Task { try await center.ask(request()) }
        _ = try await waitUntilAsync { await center.pending.count == 1 }
        await #expect(throws: ApprovalCenter.RespondError.unknownOption("maybe")) {
            try await center.respond(to: "r1", option: "maybe", channel: "cli")
        }
        #expect(await center.pending.map(\.id) == ["r1"])
        try await center.respond(to: "r1", option: "cancel", channel: "cli")
        #expect(try await waiter.value.optionId == "cancel")
    }

    @Test func cancellingTheAskerWithdrawsTheRequest() async throws {
        let center = ApprovalCenter()
        let changes = await center.changes()
        let waiter = Task { try await center.ask(request()) }
        _ = try await waitUntilAsync { await center.pending.count == 1 }
        waiter.cancel()
        await #expect(throws: CancellationError.self) { try await waiter.value }
        _ = try await waitUntilAsync { await center.pending.isEmpty }
        var seen: [ApprovalCenter.Change] = []
        for await change in changes {
            seen.append(change)
            if seen.count == 2 { break }
        }
        #expect(seen == [.requested(request()), .withdrawn(request())])
    }

    @Test func lateWatchersSeeOpenRequestsAndResolutions() async throws {
        let center = ApprovalCenter()
        let waiter = Task { try await center.ask(request("a")) }
        _ = try await waitUntilAsync { await center.pending.count == 1 }
        let changes = await center.changes()
        let response = try await center.respond(to: "a", option: "approve", channel: "window")
        _ = try await waiter.value
        var seen: [ApprovalCenter.Change] = []
        for await change in changes {
            seen.append(change)
            if seen.count == 2 { break }
        }
        #expect(seen == [.requested(request("a")), .resolved(request("a"), response)])
    }

    @Test func requestAndResponseAreCodable() throws {
        let response = ApprovalResponse(requestId: "r1", optionId: "approve", channel: "auto", respondedAt: Date(timeIntervalSince1970: 5))
        let encoder = JSONEncoder()
        #expect(try JSONDecoder().decode(ApprovalRequest.self, from: encoder.encode(request())) == request())
        #expect(try JSONDecoder().decode(ApprovalResponse.self, from: encoder.encode(response)) == response)
    }

    @Test func orchestraRequestsHaveTheExpectedOptions() {
        let score = Score(request: "r", summary: "Two tasks.", tasks: [ScoreTask(id: "t1", title: "A"), ScoreTask(id: "t2", title: "B")])
        let plan = OrchestraApprovals.plan(orchestraId: "o1", score: score)
        #expect(plan.title == "Plan ready · 2 tasks")
        #expect(plan.options.map(\.id) == ["approve", "cancel"])
        #expect(plan.context == ["orchestraId": "o1"])
        let failed = OrchestraApprovals.taskFailed(orchestraId: "o1", task: score.tasks[0], detail: "d", canRetry: false)
        #expect(failed.options.map(\.id) == ["skip", "takeOver", "cancel"])
        #expect(failed.context["taskId"] == "t1")
        #expect(OrchestraApprovals.finalReview(orchestraId: "o1", summary: "s", canAddWave: true).options.map(\.id) == ["accept", "wave", "cancel"])
    }
}

func waitUntilAsync(timeout: Duration = .seconds(5), _ condition: () async -> Bool) async throws -> Bool {
    let deadline = ContinuousClock.now + timeout
    while ContinuousClock.now < deadline {
        if await condition() { return true }
        try await Task.sleep(for: .milliseconds(10))
    }
    return await condition()
}
