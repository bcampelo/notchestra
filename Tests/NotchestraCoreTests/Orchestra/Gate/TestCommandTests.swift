import Foundation
import Testing
@testable import NotchestraCore

@Suite struct TestCommandTests {
    private func project(_ files: [String: String]) throws -> TempDir {
        let dir = try TempDir()
        for (name, text) in files {
            let url = dir.file(name)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(text.utf8).write(to: url)
        }
        return dir
    }

    private func detect(_ files: [String: String], installed: Set<String> = ["pytest"]) throws -> TestCommand? {
        let dir = try project(files)
        return TestCommand.detect(in: dir.url) { installed.contains($0) }
    }

    @Test func swiftPackage() throws {
        let command = try #require(try detect(["Package.swift": "// swift-tools-version: 6.0", "package.json": "{}"]))
        #expect(command.arguments == ["swift", "test"])
        #expect(command.display == "swift test")
        #expect(command.detectedFrom == "Package.swift")
        #expect(command.source == .detected)
    }

    @Test func packageJSONTestScriptByLockFile() throws {
        let scripts = #"{"scripts": {"test": "vitest run"}}"#
        #expect(try detect(["package.json": scripts, "node_modules/.keep": ""])?.arguments == ["npm", "test"])
        // A fresh worktree has no node_modules: npm ci first, without touching the lock file.
        #expect(try detect(["package.json": scripts, "package-lock.json": "{}"])?.arguments == ["npm", "install-ci-test"])
        #expect(try detect(["package.json": scripts, "yarn.lock": "", "node_modules/.keep": ""])?.arguments == ["yarn", "test"])
        #expect(try detect(["package.json": scripts, "pnpm-lock.yaml": ""])?.display == "pnpm install && pnpm test")
    }

    @Test func packageJSONWithoutARealTestScriptIsNoTests() throws {
        #expect(try detect(["package.json": #"{"scripts": {"build": "tsc"}}"#]) == nil)
        #expect(try detect(["package.json": #"{"scripts": {"test": "echo \"Error: no test specified\" && exit 1"}}"#]) == nil)
        #expect(try detect(["package.json": "not json"]) == nil)
    }

    @Test func pythonUsesPytestOrUnittest() throws {
        #expect(try detect(["pyproject.toml": "[tool.pytest.ini_options]\n"])?.arguments == ["pytest"])
        #expect(try detect(["tests/test_tasks.py": ""])?.detectedFrom == "tests/test_tasks.py")
        // The demo project: unittest file at the top, pytest not installed.
        let unittest = try #require(try detect(["tasks.py": "", "test_tasks.py": ""], installed: []))
        #expect(unittest.arguments == ["python3", "-m", "unittest", "discover", "-v"])
        #expect(unittest.display == "python3 -m unittest")
        #expect(try detect(["pyproject.toml": "[project]\nname = 'x'\n"]) == nil)
    }

    @Test func cargoGoAndMake() throws {
        #expect(try detect(["Cargo.toml": ""])?.arguments == ["cargo", "test"])
        #expect(try detect(["go.mod": "module x"])?.arguments == ["go", "test", "./..."])
        #expect(try detect(["Makefile": "build:\n\tcc x.c\n\ntest: build\n\t./run\n"])?.arguments == ["make", "test"])
        #expect(try detect(["Makefile": "test-unit:\n\t./run\ntest := 1\n"]) == nil)
    }

    @Test func nothingDetected() throws {
        #expect(try detect(["README.md": "hello"]) == nil)
    }

    @Test func configuredLineWinsAndRunsWithTheShell() throws {
        let dir = try project(["Package.swift": ""])
        let command = try #require(TestCommand.resolve(configured: "  npm ci && npm test ", in: dir.url))
        #expect(command.arguments == ["/bin/sh", "-c", "npm ci && npm test"])
        #expect(command.display == "npm ci && npm test")
        #expect(command.source == .configured)
        #expect(TestCommand.resolve(configured: "  ", in: dir.url)?.arguments == ["swift", "test"])
    }

    @Test func settingsKeepOneCommandPerProject() throws {
        var settings = AppSettings()
        settings.setTestCommand("make check", for: "/tmp/a/")
        #expect(settings.testCommand(for: "/tmp/a") == "make check")
        #expect(settings.testCommand(for: "/tmp/b") == nil)
        settings.setTestCommand("  ", for: "/tmp/a")
        #expect(settings.testCommands.isEmpty)
        #expect(!AppSettings().autoOpenPullRequest)

        let dir = try TempDir()
        var saved = AppSettings(autoOpenPullRequest: true)
        saved.setTestCommand("pytest -q", for: "/tmp/p")
        try saved.save(to: dir.file("settings.json"))
        #expect(AppSettings.load(from: dir.file("settings.json")) == saved)
        // Files from before: off and empty.
        try Data(#"{"openWindowShortcutEnabled": false}"#.utf8).write(to: dir.file("old.json"))
        let old = AppSettings.load(from: dir.file("old.json"))
        #expect(!old.autoOpenPullRequest && old.testCommands.isEmpty && !old.openWindowShortcutEnabled)
    }
}

@Suite struct TestGateTests {
    @Test func passesFailsAndCleansTheWorktree() async throws {
        let f = try ReviewLoopFixture()
        let gate = TestGate(runner: TestSupport.runner())
        let passing = try #require(TestCommand.configured("echo 12 tests passed; echo changed > README.md; touch junk.txt"))
        let run = try await gate.run(passing, in: f.repo.url, wave: 1)
        #expect(run.result.status == .passed)
        #expect(run.result.exitCode == 0)
        #expect(run.result.wave == 1)
        #expect(run.result.lastLine == "12 tests passed")
        #expect(run.output.contains("12 tests passed"))
        #expect(run.result.letsThrough)
        // What the tests wrote is gone: the next merges find the worktree clean.
        #expect(try f.shell("git status --porcelain").isEmpty)
        #expect(try f.shell("cat README.md") == "hello")

        let failing = try #require(TestCommand.configured("echo 'FAILED (failures=1)' >&2; exit 3"))
        let failed = try await gate.run(failing, in: f.repo.url).result
        #expect(failed.status == .failed)
        #expect(failed.exitCode == 3)
        #expect(failed.outputTail == ["FAILED (failures=1)"])
        #expect(!failed.letsThrough)
        #expect(failed.description == "echo 'FAILED (failures=1)' >&2; exit 3 failed with code 3 in 0 s.")
    }

    @Test func missingProgramTimeoutAndNoTests() async throws {
        let f = try ReviewLoopFixture()
        let missing = try await TestGate(runner: TestSupport.runner()).run(
            TestCommand(arguments: ["no-such-test-runner-xyz"]), in: f.repo.url
        ).result
        #expect(missing.status == .couldNotRun)
        #expect(missing.detail == "'no-such-test-runner-xyz' not found in PATH")

        let slow = try await TestGate(runner: TestSupport.runner(), timeoutSeconds: 1).run(
            TestCommand.configured("sleep 5"), in: f.repo.url
        ).result
        #expect(slow.status == .couldNotRun)
        #expect(slow.detail == "timed out after 1 s")

        let none = try await TestGate(runner: TestSupport.runner()).run(nil, in: f.repo.url)
        #expect(none.result.status == .noTests)
        #expect(none.result.letsThrough)
    }

    @Test func testWaveTaskCarriesTheCommandAndTheOutput() {
        let result = TestGateResult(
            status: .failed, command: TestCommand(arguments: ["swift", "test"]), exitCode: 1,
            outputTail: (1...50).map { "line \($0)" }
        )
        let task = CorrectionWave.testTask(from: result, wave: 2)
        #expect(task.id == "w2-1")
        #expect(task.title == "Make the tests pass")
        #expect(task.description.contains("Command: `swift test` (exit code 1)."))
        #expect(task.description.contains("line 50"))
        #expect(task.description.contains("line 11"))
        #expect(!task.description.contains("line 10\n"))
        #expect(task.criteria.first == "`swift test` exits with code 0 in the project folder.")
        #expect(task.role == "Testes")
    }
}
