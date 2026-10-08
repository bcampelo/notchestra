import Foundation
import Testing
@testable import NotchestraCore

@Suite struct AgentCheckTests {
    @Test func respondedWithTheLastLine() async throws {
        let agent = TestSupport.agent(script: "fake-executor.sh")
        let result = try await AgentCheck.run(agent, runner: TestSupport.runner())
        guard case .responded(let reply, let seconds) = result else {
            Issue.record("Expected responded, got \(result)")
            return
        }
        #expect(reply == "Changed fake-output.txt.")
        #expect(seconds >= 0)
        #expect(result.succeeded)
    }

    @Test func runsInAnEmptyGitRepositoryThatIsRemovedAfterwards() async throws {
        let agent = AgentDefinition(
            id: "sh", name: "sh", executable: "/bin/sh",
            arguments: ["-c", "echo \"$(git rev-parse --is-inside-work-tree) $(ls -A | grep -v '^.git$' | wc -l | tr -d ' ') $PWD\"", "{prompt}"],
            timeoutSeconds: 10
        )
        let result = try await AgentCheck.run(agent, runner: TestSupport.runner())
        guard case .responded(let reply, _) = result else {
            Issue.record("Expected responded, got \(result)")
            return
        }
        let parts = reply.split(separator: " ", maxSplits: 2).map(String.init)
        #expect(parts.count == 3)
        #expect(parts.first == "true")
        #expect(parts.dropFirst().first == "0")
        if let folder = parts.last {
            #expect(folder.contains("notchestra-check-"))
            #expect(!FileManager.default.fileExists(atPath: folder))
        }
    }

    @Test func passesTheTestPromptAsOneArgument() async throws {
        let agent = AgentDefinition(id: "sh", name: "sh", executable: "/bin/sh", arguments: ["-c", "echo \"$0\"", "{prompt}"], timeoutSeconds: 10)
        let result = try await AgentCheck.run(agent, runner: TestSupport.runner())
        #expect(result == .responded(reply: AgentCheck.prompt, seconds: secondsOf(result)))
    }

    @Test func expiredSessionReportsTheMessageFromTheJSON() async throws {
        let tmp = try TempDir()
        let agent = TestSupport.agent(
            script: "fake-reviewer.sh", output: .json(textPath: "result", errorPath: "is_error"),
            env: [
                "FAKE_STATE_FILE": tmp.file("state").path, "FAKE_OUTPUT_JSON": "1",
                "FAKE_ERROR_MESSAGE": "Failed to authenticate. OAuth token has expired.",
            ]
        )
        let result = try await AgentCheck.run(agent, runner: TestSupport.runner())
        #expect(result == .failed(exitCode: 1, message: "Failed to authenticate. OAuth token has expired."))
        #expect(!result.succeeded)
    }

    @Test func nonZeroExitUsesStderr() async throws {
        let agent = TestSupport.agent(script: "fake-executor.sh", env: ["FAKE_EXIT_CODE": "3"])
        let result = try await AgentCheck.run(agent, runner: TestSupport.runner())
        #expect(result == .failed(exitCode: 3, message: "fake-executor: working"))
    }

    @Test func emptyAnswerIsAFailureWithTheReason() async throws {
        let tmp = try TempDir()
        let agent = TestSupport.agent(
            script: "fake-reviewer.sh", output: .json(textPath: "response", permissionDenialsPath: "denied_actions"),
            env: ["FAKE_STATE_FILE": tmp.file("state").path, "FAKE_AGY_DENIED": "1"]
        )
        let result = try await AgentCheck.run(agent, runner: TestSupport.runner())
        guard case .emptyAnswer(let message?) = result else {
            Issue.record("Expected emptyAnswer, got \(result)")
            return
        }
        #expect(message.contains("headless mode cannot prompt for"))
        #expect(!result.succeeded)
        #expect(result.looksLikePermissionProblem)
        #expect(!result.looksLikeLoginProblem)
        #expect(AgentHealth.resolve(availability: nil, check: result, isTesting: false) == .failed)
        #expect(!AgentCheck.Result.emptyAnswer(message: nil).looksLikePermissionProblem)
    }

    @Test func missingExecutable() async throws {
        let agent = AgentDefinition(id: "x", name: "X", executable: "notchestra-missing-cli", arguments: ["{prompt}"], timeoutSeconds: 5)
        let result = try await AgentCheck.run(agent, runner: TestSupport.runner())
        #expect(result == .notFound(executable: "notchestra-missing-cli"))
    }

    @Test func timeoutIsReported() async throws {
        let agent = TestSupport.agent(script: "fake-slow.sh", timeout: 1, env: ["FAKE_SLEEP": "20"])
        let result = try await AgentCheck.run(agent, runner: TestSupport.runner(grace: .milliseconds(200)))
        #expect(result == .timedOut(seconds: 1))
    }

    @Test func recognizesLoginProblems() {
        let expired = AgentCheck.Result.failed(exitCode: 1, message: "Failed to authenticate. API Error: 401 OAuth token has expired")
        #expect(expired.looksLikeLoginProblem)
        #expect(AgentCheck.Result.failed(exitCode: 1, message: "Not logged in. Run kiro-cli login").looksLikeLoginProblem)
        #expect(!AgentCheck.Result.failed(exitCode: 2, message: "unknown flag --foo").looksLikeLoginProblem)
        #expect(!AgentCheck.Result.failed(exitCode: 1, message: nil).looksLikeLoginProblem)
        #expect(!AgentCheck.Result.timedOut(seconds: 5).looksLikeLoginProblem)
    }

    @Test func longTimeoutsAreCapped() {
        #expect(AgentCheck.timeoutLimit == 120)
    }

    @Test func replyIsTheLastNonEmptyLineShortened() {
        #expect(AgentCheck.reply(from: "Thinking…\n\nOK\n\n") == "OK")
        #expect(AgentCheck.reply(from: "") == "")
        let long = String(repeating: "a", count: 500)
        #expect(AgentCheck.reply(from: long).count == AgentCheck.replyLimit)
        #expect(AgentCheck.reply(from: long).hasSuffix("…"))
    }

    private func secondsOf(_ result: AgentCheck.Result) -> Double {
        if case .responded(_, let seconds) = result { return seconds }
        return -1
    }
}

@Suite struct AgentVersionTests {
    @Test func readsTheFirstLine() async {
        // The fixture receives "--version" as its prompt and prints a summary line first.
        let fake = TestSupport.agent(script: "fake-executor.sh", env: ["FAKE_NO_CHANGES": "1"])
        #expect(await AgentVersion.read(fake, runner: TestSupport.runner()) == "Fake executor received a prompt with 9 characters.")
    }

    @Test func failureMeansNoVersion() async {
        let fake = TestSupport.agent(script: "fake-executor.sh", env: ["FAKE_EXIT_CODE": "2"])
        #expect(await AgentVersion.read(fake, runner: TestSupport.runner()) == nil)
        let missing = AgentDefinition(id: "x", name: "X", executable: "notchestra-missing-cli", arguments: ["{prompt}"], timeoutSeconds: 5)
        #expect(await AgentVersion.read(missing, runner: TestSupport.runner()) == nil)
    }

    @Test func parsesStdoutThenStderr() {
        #expect(AgentVersion.parse(stdout: "\n  2.0.14 (Claude Code)\nmore", stderr: "") == "2.0.14 (Claude Code)")
        #expect(AgentVersion.parse(stdout: "", stderr: "codex-cli 0.50.0\n") == "codex-cli 0.50.0")
        #expect(AgentVersion.parse(stdout: "\u{1B}[1mkiro-cli 1.2.3\u{1B}[0m", stderr: "") == "kiro-cli 1.2.3")
        #expect(AgentVersion.parse(stdout: " \n", stderr: "") == nil)
        #expect(AgentVersion.parse(stdout: String(repeating: "v", count: 200), stderr: "")?.count == AgentVersion.lengthLimit)
    }
}

@Suite struct AgentHealthTests {
    @Test func testingWins() {
        #expect(AgentHealth.resolve(availability: .notFound, check: .responded(reply: "OK", seconds: 1), isTesting: true) == .testing)
    }

    @Test func lastTestWinsOverTheLookup() {
        let installed = AgentAvailability.installed(path: "/bin/x")
        #expect(AgentHealth.resolve(availability: installed, check: .responded(reply: "", seconds: 1), isTesting: false) == .responded)
        #expect(AgentHealth.resolve(availability: installed, check: .failed(exitCode: 1, message: nil), isTesting: false) == .failed)
        #expect(AgentHealth.resolve(availability: installed, check: .timedOut(seconds: 5), isTesting: false) == .failed)
        #expect(AgentHealth.resolve(availability: installed, check: .couldNotStart(reason: "x"), isTesting: false) == .failed)
        #expect(AgentHealth.resolve(availability: installed, check: .notFound(executable: "x"), isTesting: false) == .notFound)
    }

    @Test func withoutATestUsesTheLookup() {
        #expect(AgentHealth.resolve(availability: nil, check: nil, isTesting: false) == .checking)
        #expect(AgentHealth.resolve(availability: .notFound, check: nil, isTesting: false) == .notFound)
        #expect(AgentHealth.resolve(availability: .installed(path: "/bin/x"), check: nil, isTesting: false) == .installed)
    }
}
