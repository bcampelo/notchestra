import Foundation
import Testing
@testable import NotchestraCore

@Suite struct AgentRunnerTests {
    let runner = TestSupport.runner()

    // MARK: Arguments and output

    @Test func replacesPromptPlaceholderInEveryArgument() {
        let agent = AgentDefinition(
            id: "a", name: "A", executable: "x",
            arguments: ["-p", "{prompt}", "--note={prompt}!", "plain"], timeoutSeconds: 1
        )
        #expect(agent.arguments(withPrompt: "hi") == ["-p", "hi", "--note=hi!", "plain"])
    }

    @Test func promptIsPassedLiterallyWithoutShell() async throws {
        let tmp = try TempDir()
        let prompt = #"it's "quoted" $(touch pwned) `id` ; echo nope"#
        let agent = AgentDefinition(
            id: "printf", name: "printf", executable: "/usr/bin/printf",
            arguments: ["%s", "{prompt}"], timeoutSeconds: 5
        )
        let result = try await runner.run(agent, prompt: prompt, workingDirectory: tmp.url)
        #expect(result.exitCode == 0)
        #expect(result.rawOutput == prompt)
        #expect(!FileManager.default.fileExists(atPath: tmp.file("pwned").path))
    }

    @Test func extractsTextPathFromJSONOutput() async throws {
        let tmp = try TempDir()
        let agent = TestSupport.agent(
            script: "fake-reviewer.sh", output: .json(textPath: "result"),
            env: ["FAKE_STATE_FILE": tmp.file("state").path, "FAKE_OUTPUT_JSON": "1", "FAKE_APPROVE_AT": "1"]
        )
        let result = try await runner.run(agent, prompt: "review", workingDirectory: tmp.url)
        #expect(result.rawOutput.hasPrefix("{"))
        #expect(result.text.hasPrefix("Looks good to me."))
        #expect(try VerdictParser.parse(result.text).approved)
    }

    @Test func textOutputStripsANSI() async throws {
        let tmp = try TempDir()
        let agent = AgentDefinition(
            id: "color", name: "color", executable: "/usr/bin/printf",
            arguments: ["\u{1B}[31m%s\u{1B}[0m\n", "{prompt}"], timeoutSeconds: 5
        )
        let lines = Collector<AgentOutputLine>()
        let result = try await runner.run(agent, prompt: "red", workingDirectory: tmp.url) { lines.append($0) }
        #expect(result.text == "red")
        #expect(lines.items == [AgentOutputLine(stream: .stdout, text: "red")])
    }

    @Test func streamsStdoutAndStderrLines() async throws {
        let tmp = try TempDir()
        let agent = TestSupport.agent(script: "fake-executor.sh")
        let lines = Collector<AgentOutputLine>()
        let result = try await runner.run(agent, prompt: "do it", workingDirectory: tmp.url) { lines.append($0) }

        #expect(result.exitCode == 0)
        #expect(lines.items.contains(AgentOutputLine(stream: .stderr, text: "fake-executor: working")))
        #expect(lines.items.filter { $0.stream == .stdout }.map(\.text) == [
            "Fake executor received a prompt with 5 characters.",
            "Changed fake-output.txt.",
        ])
        #expect(try String(contentsOf: tmp.file("fake-output.txt"), encoding: .utf8) == "line 1\n")
    }

    @Test func streamAPIYieldsLinesThenResult() async throws {
        let tmp = try TempDir()
        let agent = TestSupport.agent(script: "fake-executor.sh")
        var outputs = 0
        var finished: AgentResult?
        for try await update in runner.stream(agent, prompt: "x", workingDirectory: tmp.url) {
            switch update {
            case .output: 
                #expect(finished == nil)
                outputs += 1
            case .finished(let result): finished = result
            }
        }
        #expect(outputs == 3)
        #expect(finished?.exitCode == 0)
    }

    // MARK: Process environment

    @Test func stdinIsNullDevice() async throws {
        let tmp = try TempDir()
        // `cat` with no arguments reads stdin; it would hang until the timeout if stdin were a pipe or a TTY.
        let agent = AgentDefinition(
            id: "cat", name: "cat", executable: "/bin/sh",
            arguments: ["-c", "cat; echo done:{prompt}"], timeoutSeconds: 5
        )
        let result = try await runner.run(agent, prompt: "x", workingDirectory: tmp.url)
        #expect(result.text == "done:x")
        #expect(result.duration < .seconds(2))
    }

    @Test func setsCleanTerminalEnvironmentAndAgentOverrides() async throws {
        let tmp = try TempDir()
        let agent = AgentDefinition(
            id: "env", name: "env", executable: "/usr/bin/env", arguments: [],
            timeoutSeconds: 5, environment: ["MY_FLAG": "yes", "TERM": "xterm-mono"]
        )
        let runner = AgentRunner(path: { "/custom/bin:/usr/bin:/bin" })
        let result = try await runner.run(agent, prompt: "", workingDirectory: tmp.url)
        let lines = Set(result.rawOutput.split(separator: "\n").map(String.init))
        #expect(lines.contains("NO_COLOR=1"))
        #expect(lines.contains("PATH=/custom/bin:/usr/bin:/bin"))
        #expect(lines.contains("MY_FLAG=yes"))
        #expect(lines.contains("TERM=xterm-mono"), "agent environment wins over defaults")
    }

    @Test func defaultEnvironmentUsesDumbTerminal() {
        let env = AgentRunner.environment(path: "/bin", overrides: nil)
        #expect(env["TERM"] == "dumb")
        #expect(env["NO_COLOR"] == "1")
        #expect(env["PATH"] == "/bin")
    }

    @Test func runsInWorkingDirectory() async throws {
        let tmp = try TempDir()
        let agent = AgentDefinition(id: "pwd", name: "pwd", executable: "/bin/pwd", arguments: [], timeoutSeconds: 5)
        let result = try await runner.run(agent, prompt: "", workingDirectory: tmp.url)
        #expect(result.text == tmp.url.path)
    }

    @Test func resolvesBareExecutableFromPath() {
        #expect(AgentRunner.resolveExecutable("sh", searchPath: "/nope:/bin")?.path == "/bin/sh")
        #expect(AgentRunner.resolveExecutable("sh", searchPath: "/nope") == nil)
        #expect(AgentRunner.resolveExecutable("/bin/sh", searchPath: "")?.path == "/bin/sh")
    }

    @Test func missingExecutableThrows() async throws {
        let tmp = try TempDir()
        let agent = AgentDefinition(
            id: "ghost", name: "ghost", executable: "definitely-not-installed-xyz", arguments: ["{prompt}"],
            timeoutSeconds: 5
        )
        await #expect {
            try await runner.run(agent, prompt: "x", workingDirectory: tmp.url)
        } throws: { error in
            if case .executableNotFound("definitely-not-installed-xyz") = error as? AgentRunnerError { return true }
            return false
        }
    }

    // MARK: Exit codes, timeout and cancellation

    @Test func nonZeroExitIsReportedNotThrown() async throws {
        let tmp = try TempDir()
        let agent = TestSupport.agent(script: "fake-executor.sh", env: ["FAKE_EXIT_CODE": "3"])
        let result = try await runner.run(agent, prompt: "x", workingDirectory: tmp.url)
        #expect(result.exitCode == 3)
    }

    @Test func timeoutTerminatesProcess() async throws {
        let tmp = try TempDir()
        let pidFile = tmp.file("pid")
        let agent = TestSupport.agent(
            script: "fake-slow.sh", timeout: 1,
            env: ["FAKE_SLEEP": "30", "FAKE_PID_FILE": pidFile.path]
        )
        let start = ContinuousClock.now
        await #expect {
            try await runner.run(agent, prompt: "x", workingDirectory: tmp.url)
        } throws: { error in
            guard case .timedOut(let id, 1, let partial) = error as? AgentRunnerError else { return false }
            return id == "fake" && partial.contains("fake-slow: sleeping")
        }
        #expect(ContinuousClock.now - start < .seconds(5))
        let pid = try #require(pid_t(String(contentsOf: pidFile, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)))
        #expect(!TestSupport.isAlive(pid))
    }

    @Test func timeoutEscalatesToSIGKILLWhenTermIsIgnored() async throws {
        let tmp = try TempDir()
        let pidFile = tmp.file("pid")
        let agent = TestSupport.agent(
            script: "fake-slow.sh", timeout: 1,
            env: ["FAKE_SLEEP": "30", "FAKE_PID_FILE": pidFile.path, "FAKE_IGNORE_TERM": "1"]
        )
        let start = ContinuousClock.now
        await #expect(throws: AgentRunnerError.self) {
            try await runner.run(agent, prompt: "x", workingDirectory: tmp.url)
        }
        let elapsed = ContinuousClock.now - start
        // 1 s timeout + 0.5 s grace before SIGKILL.
        #expect(elapsed >= .milliseconds(1400))
        #expect(elapsed < .seconds(5))
        let pid = try #require(pid_t(String(contentsOf: pidFile, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)))
        #expect(!TestSupport.isAlive(pid))
    }

    @Test func cancellingTaskKillsProcess() async throws {
        let tmp = try TempDir()
        let pidFile = tmp.file("pid")
        let agent = TestSupport.agent(
            script: "fake-slow.sh", timeout: 60,
            env: ["FAKE_SLEEP": "30", "FAKE_PID_FILE": pidFile.path]
        )
        let runner = runner
        let task = Task { try await runner.run(agent, prompt: "x", workingDirectory: tmp.url) }
        #expect(try await waitUntil { FileManager.default.fileExists(atPath: pidFile.path) })
        let pid = try #require(pid_t(String(contentsOf: pidFile, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)))
        #expect(TestSupport.isAlive(pid))

        let start = ContinuousClock.now
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(ContinuousClock.now - start < .seconds(3))
        #expect(!TestSupport.isAlive(pid))
    }

    @Test func cancellingStreamConsumerKillsProcess() async throws {
        let tmp = try TempDir()
        let pidFile = tmp.file("pid")
        let agent = TestSupport.agent(
            script: "fake-slow.sh", timeout: 60,
            env: ["FAKE_SLEEP": "30", "FAKE_PID_FILE": pidFile.path]
        )
        let runner = runner
        let consumer = Task {
            for try await _ in runner.stream(agent, prompt: "x", workingDirectory: tmp.url) {}
        }
        #expect(try await waitUntil { FileManager.default.fileExists(atPath: pidFile.path) })
        let pid = try #require(pid_t(String(contentsOf: pidFile, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)))
        consumer.cancel()
        _ = await consumer.result
        #expect(try await waitUntil(timeout: .seconds(3)) { !TestSupport.isAlive(pid) })
    }
}
