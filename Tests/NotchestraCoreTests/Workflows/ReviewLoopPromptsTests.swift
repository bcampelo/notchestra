import Foundation
import Testing
@testable import NotchestraCore

@Suite struct ReviewLoopPromptsTests {
    let config = ReviewLoopConfig(
        executor: "kiro", reviewer: "claude", workingDirectory: "/tmp/project",
        task: "Add a login screen", acceptanceCriteria: ["Builds", "Has tests"]
    )

    @Test func firstRoundExecutorPrompt() {
        #expect(ReviewLoopPrompts.executor(config: config, round: 1, feedback: nil) == """
        You are working in: /tmp/project
        Task:
        Add a login screen
        Acceptance criteria:
        - Builds
        - Has tests
        Implement the task. When done, briefly summarize what you changed.
        """)
    }

    @Test func laterRoundExecutorPromptIncludesFeedback() {
        let verdict = Verdict(approved: false, summary: "Missing tests.", issues: [
            .init(severity: .high, description: "No tests", file: "Tests/LoginTests.swift"),
            .init(severity: .low, description: "Typo in label"),
        ])
        #expect(ReviewLoopPrompts.executor(config: config, round: 3, feedback: verdict) == """
        You are working in: /tmp/project
        Task:
        Add a login screen
        Acceptance criteria:
        - Builds
        - Has tests
        A reviewer rejected the previous attempt (round 2).
        Summary: Missing tests.
        Issues to fix:
        - [high] No tests (Tests/LoginTests.swift)
        - [low] Typo in label
        Fix these issues. Do not redo work that was already accepted.
        """)
    }

    @Test func reviewerPromptMatchesArchitecture() {
        #expect(ReviewLoopPrompts.reviewer(config: config, baseCommit: "abc123") == """
        You are a strict code reviewer working in: /tmp/project
        Task given to another agent:
        Add a login screen
        Acceptance criteria:
        - Builds
        - Has tests
        Inspect the changes since commit abc123 (use git diff) and run the checks you need.
        Do not modify any files.
        End your answer with exactly one block in this format:
        <<<NOTCHESTRA_VERDICT
        {"approved": true|false, "summary": "...", "issues": [{"severity": "high|medium|low", "description": "...", "file": "optional"}]}
        NOTCHESTRA_VERDICT>>>
        Write the summary and the issue descriptions in the language the user wrote the task (or the request) in. Keep the block keys and the severity values in English.
        Approve only if every acceptance criterion is met.
        """)
    }

    @Test func emptyCriteriaAreExplicit() {
        #expect(ReviewLoopPrompts.criteria([]) == "- (none)")
    }
}

@Suite struct ReviewLoopConfigTests {
    @Test func loadsExampleWithDefaults() throws {
        let config = try ReviewLoopConfig.load(from: TestSupport.repoRoot.appendingPathComponent("examples/review-loop.json"))
        #expect(config.executor == "kiro")
        #expect(config.reviewer == "claude")
        #expect(config.maxRounds == 5)
        #expect(config.gitCheckpoints)
        #expect(config.acceptanceCriteria.count == 3)
    }

    @Test func optionalFieldsHaveDefaults() throws {
        let json = #"{"executor": "a", "reviewer": "b", "workingDirectory": ".", "task": "t"}"#
        let config = try JSONDecoder().decode(ReviewLoopConfig.self, from: Data(json.utf8))
        #expect(config.maxRounds == 5)
        #expect(config.gitCheckpoints == true)
        #expect(config.acceptanceCriteria == [])
    }
}
