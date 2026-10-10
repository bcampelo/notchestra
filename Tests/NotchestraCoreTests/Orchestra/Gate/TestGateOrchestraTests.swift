import Foundation
import Testing
@testable import NotchestraCore

/// The test gate inside an orchestra: fake agents, a temporary repository and shell test commands.
@Suite(.serialized) struct TestGateOrchestraTests {
    let f: OrchestraFixture
    init() throws { f = try OrchestraFixture() }

    @Test func withoutTestsItSaysSoAndGoesOn() async throws {
        let events = try await f.run(f.orchestra(f.catalog()))
        let s = events.skeleton
        #expect(s.suffix(3) == ["tests 0 none", "tests noTests", "finished completed"])
        #expect(try #require(s.firstIndex(of: "tests 0 none")) > (try #require(s.lastIndex { $0.hasPrefix("merged ") })))
        let record = try f.orchestras.record(id: "o1")
        #expect(record.tests?.map(\.status) == [.noTests])
        #expect(record.baseBranch == "main")
    }

    @Test func failingTestsGetACorrectionWaveAndRunAgain() async throws {
        // The plan writes a.txt, b.txt and c.txt; only the test wave writes fake-output.txt.
        let events = try await f.run(f.orchestra(f.catalog(), testCommand: "echo checking; test -f fake-output.txt"))
        let s = events.skeleton
        let failed = try #require(s.firstIndex(of: "tests failed"))
        let wave = try #require(s.firstIndex(of: "wave 1 w1-1"))
        let merged = try #require(s.firstIndex(of: "merged w1-1"))
        let passed = try #require(s.firstIndex(of: "tests passed"))
        #expect(failed < wave && wave < merged && merged < passed)
        #expect(s.last == "finished completed")
        #expect(!s.contains("ask testsFailed"))
        guard case .waveStarted(_, let tasks)? = events.first(where: { if case .waveStarted = $0 { true } else { false } }) else {
            Issue.record("no wave"); return
        }
        #expect(tasks[0].title == "Make the tests pass")
        #expect(tasks[0].executor != nil && tasks[0].reviewer != nil)
        #expect(try f.shell("git show notchestra/orq-o1:fake-output.txt") == "line 1")

        // Both runs are on disk, with their whole output.
        let state = try f.orchestras.state(id: "o1")
        #expect(state.testResults.map(\.status) == [.failed, .passed])
        #expect(state.testResults[1].wave == 1)
        let log = f.orchestras.directory(for: "o1").appendingPathComponent("tests/tests-1.log")
        #expect(try String(contentsOf: log, encoding: .utf8) == "checking")
        // Live test output is not stored in events.jsonl.
        #expect(!(try f.orchestras.events(id: "o1")).contains { if case .testOutput = $0.event { true } else { false } })
    }

    @Test func stillFailingAsksAndAutoApproveGoesOn() async throws {
        let events = try await f.run(f.orchestra(f.catalog(), testCommand: "exit 2"))
        let s = events.skeleton
        #expect(s.filter { $0 == "tests failed" }.count == 2)
        #expect(s.suffix(4) == ["tests failed", "ask testsFailed", "answer proceed", "finished completed"])
    }

    @Test func theUserCanAskOneMoreWaveOrCancel() async throws {
        let answers = Answers(["wave", "cancel"])
        let events = try await f.run(f.orchestra(f.catalog(), autoApprove: false, testCommand: "exit 2")) { request, _ in
            request.kind == .planApproval ? "approve" : (request.kind == .testsFailed ? answers.next() : nil)
        }
        let s = events.skeleton
        #expect(s.contains("wave 1 w1-1"))
        #expect(s.contains("wave 2 w2-1"))
        #expect(s.filter { $0 == "tests failed" }.count == 3)
        #expect(s.suffix(3) == ["ask testsFailed", "answer cancel", "finished cancelled"])
        #expect(try f.shell("git branch --list 'notchestra/orq-o1'").contains("notchestra/orq-o1"))
    }

    @Test func aMissingCommandInsideTheShellIsAFailure() async throws {
        let events = try await f.run(f.orchestra(f.catalog(), testCommand: "no-such-test-runner-xyz"))
        let s = events.skeleton
        // /bin/sh runs and the command is missing: exit 127, a failure, so one wave first.
        #expect(s.contains("wave 1 w1-1"))
        #expect(s.last == "finished completed")
    }

    @Test func turnedOffItIsSkipped() async throws {
        let events = try await f.run(f.orchestra(f.catalog(), runTests: false, testCommand: "exit 2"))
        #expect(events.skeleton.suffix(2) == ["tests skipped", "finished completed"])
    }

    @Test func theFinalReviewSeesTheTestsAndTheyRunAgainBeforeEachReview() async throws {
        let prompt = f.base.scratch.file("review-prompt.txt")
        let events = try await f.run(f.orchestra(
            f.catalog(plannerEnv: ["FAKE_REVIEW_PROMPT_FILE": prompt.path, "FAKE_REVIEW_APPROVE_AT": "2"]),
            finalReview: true, testCommand: "echo ok"
        ))
        let s = events.skeleton
        #expect(s.filter { $0 == "tests passed" }.count == 2)
        #expect(s.suffix(5) == ["tests 1", "tests passed", "review 1", "verdict 1 approved", "finished approved"])
        let text = try String(contentsOf: prompt, encoding: .utf8)
        #expect(text.contains("Test gate on this branch: echo ok passed in"))
    }
}

final class Answers: @unchecked Sendable {
    private let lock = NSLock()
    private var items: [String]
    init(_ items: [String]) { self.items = items }
    func next() -> String? { lock.withLock { items.isEmpty ? nil : items.removeFirst() } }
}
