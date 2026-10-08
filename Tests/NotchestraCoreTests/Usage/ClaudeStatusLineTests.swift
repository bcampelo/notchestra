import Foundation
import Testing
@testable import NotchestraCore

@Suite struct ClaudeStatusLineTests {
    private let now = Date(timeIntervalSince1970: 1_791_507_600)
    private let claude = AgentDefinition(id: "claude", name: "Claude", executable: "claude", arguments: ["{prompt}"], timeoutSeconds: 5)

    private func setup(_ dir: TempDir) -> ClaudeStatusLineSetup {
        // A space in the path, like "Application Support".
        let support = dir.url.appendingPathComponent("App Support/Notchestra")
        return ClaudeStatusLineSetup(
            settingsFile: dir.url.appendingPathComponent(".claude/settings.json"),
            scriptFile: support.appendingPathComponent("bin/claude-statusline.sh"),
            usageFile: support.appendingPathComponent("usage/claude.json"),
            stateFile: support.appendingPathComponent("usage/claude-statusline-setup.json"),
            backupDirectory: support.appendingPathComponent("backups")
        )
    }

    private func writeSettings(_ setup: ClaudeStatusLineSetup, _ json: String) throws {
        try FileManager.default.createDirectory(at: setup.settingsFile.deletingLastPathComponent(), withIntermediateDirectories: true)
        try json.write(to: setup.settingsFile, atomically: true, encoding: .utf8)
    }

    private func settings(_ setup: ClaudeStatusLineSetup) throws -> [String: Any] {
        try #require(JSONSerialization.jsonObject(with: Data(contentsOf: setup.settingsFile)) as? [String: Any])
    }

    /// Runs the status line command the way Claude does (through a shell) with `input` on stdin.
    private func runStatusLine(_ setup: ClaudeStatusLineSetup, input: String) throws -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", setup.command]
        let stdin = Pipe()
        let stdout = Pipe()
        process.standardInput = stdin
        process.standardOutput = stdout
        process.standardError = FileHandle.nullDevice
        try process.run()
        stdin.fileHandleForWriting.write(Data(input.utf8))
        try stdin.fileHandleForWriting.close()
        let data = stdout.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return String(decoding: data, as: UTF8.self)
    }

    private var statusInput: String {
        get throws { try String(contentsOfFile: TestSupport.fixture("usage/claude-statusline.json"), encoding: .utf8) }
    }

    /// The bare status JSON Claude sends (the fixture wraps it with captured_at).
    private var bareStatus: String {
        get throws {
            let root = try #require(JSONSerialization.jsonObject(with: Data(statusInput.utf8)) as? [String: Any])
            return String(decoding: try JSONSerialization.data(withJSONObject: root["status"]!, options: [.prettyPrinted]), as: UTF8.self)
        }
    }

    @Test func enableWithoutSettingsCreatesTheFileAndTheScriptSavesLimits() async throws {
        let dir = try TempDir()
        let setup = setup(dir)
        #expect(setup.status() == .disabled)
        let plan = try setup.plan(now: now)
        #expect(plan.createsSettingsFile)
        #expect(plan.currentStatusLine == nil)
        #expect(plan.chainedCommand == nil)
        #expect(plan.backupFile == nil)
        #expect(plan.newStatusLine.contains(#""type" : "command""#))
        try setup.enable(plan)
        #expect(setup.status() == .enabled(chained: nil))
        let statusLine = try #require(try settings(setup)["statusLine"] as? [String: String])
        #expect(statusLine == ["type": "command", "command": setup.command])

        // Multi-line JSON, like Claude sends it.
        let output = try runStatusLine(setup, input: bareStatus)
        #expect(output == "5h 85% · 7d 41%\n")
        let reading = await ClaudeUsageSource(file: setup.usageFile, isEnabled: { setup.isEnabled }).read(agent: claude, now: Date())
        let snapshot = try #require(reading.snapshot)
        #expect(snapshot.windows.map(\.usedPercent) == [85.4, 41.2])
        #expect(abs(snapshot.readAt.timeIntervalSinceNow) < 60)
    }

    @Test func statusWithoutLimitsKeepsTheLastSavedFile() throws {
        let dir = try TempDir()
        let setup = setup(dir)
        try setup.enable(setup.plan(now: now))
        _ = try runStatusLine(setup, input: bareStatus)
        let saved = try Data(contentsOf: setup.usageFile)
        let output = try runStatusLine(setup, input: #"{"model":{"display_name":"Opus"},"session_id":"x"}"#)
        #expect(output == "Notchestra\n")
        #expect(try Data(contentsOf: setup.usageFile) == saved)
    }

    @Test func keepsOtherSettingsAndBacksUpTheOriginalBytes() throws {
        let dir = try TempDir()
        let setup = setup(dir)
        let original = "{\n  \"model\": \"opus\",\n  \"enabledPlugins\": {\"a\": true},\n  \"theme\": \"dark\"\n}\n"
        try writeSettings(setup, original)
        let plan = try setup.plan(now: now)
        #expect(!plan.createsSettingsFile)
        #expect(plan.reformatsFile)
        let backup = try #require(plan.backupFile)
        #expect(backup.lastPathComponent.hasPrefix("claude-settings-"))
        try setup.enable(plan)
        #expect(try String(contentsOf: backup, encoding: .utf8) == original)
        let root = try settings(setup)
        #expect(root["model"] as? String == "opus")
        #expect((root["enabledPlugins"] as? [String: Bool]) == ["a": true])
        #expect(root["theme"] as? String == "dark")
    }

    @Test func existingStatusLineIsChainedNotOverwritten() throws {
        let dir = try TempDir()
        let setup = setup(dir)
        let mine = dir.url.appendingPathComponent("my status.sh")
        try "#!/bin/sh\ninput=$(cat)\ncase \"$input\" in *rate_limits*) echo \"mine: has limits\";; *) echo mine;; esac\n"
            .write(to: mine, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: mine.path)
        let previousCommand = "'\(mine.path)'"
        try writeSettings(setup, #"{"statusLine": {"type": "command", "command": "\#(previousCommand)", "padding": 2}}"#)

        let plan = try setup.plan(now: now)
        #expect(plan.chainedCommand == previousCommand)
        #expect(plan.currentStatusLine?.contains("my status.sh") == true)
        try setup.enable(plan)
        #expect(setup.status() == .enabled(chained: previousCommand))
        let statusLine = try #require(try settings(setup)["statusLine"] as? [String: Any])
        #expect(statusLine["command"] as? String == setup.command)
        #expect(statusLine["padding"] as? Int == 2) // Other keys stay.

        // The previous command still gets the same input and its output is shown.
        #expect(try runStatusLine(setup, input: bareStatus) == "mine: has limits\n")
        #expect(FileManager.default.fileExists(atPath: setup.usageFile.path))

        // Enabling again does not chain the Notchestra script to itself.
        let again = try setup.plan(now: now.addingTimeInterval(1))
        #expect(again.chainedCommand == previousCommand)
        try setup.enable(again)
        #expect(try runStatusLine(setup, input: "{}") == "mine\n")

        // Disabling puts the user's status line back, as it was.
        try setup.disable(now: now.addingTimeInterval(2))
        let restored = try #require(try settings(setup)["statusLine"] as? [String: Any])
        #expect(restored["command"] as? String == previousCommand)
        #expect(restored["padding"] as? Int == 2)
        #expect(setup.status() == .disabled)
        #expect(!FileManager.default.fileExists(atPath: setup.scriptFile.path))
    }

    @Test func disableWithoutPreviousRemovesTheKey() throws {
        let dir = try TempDir()
        let setup = setup(dir)
        try writeSettings(setup, #"{"model": "opus"}"#)
        try setup.enable(setup.plan(now: now))
        let backup = try #require(try setup.disable(now: now.addingTimeInterval(5)))
        #expect(FileManager.default.fileExists(atPath: backup.path))
        let root = try settings(setup)
        #expect(root["statusLine"] == nil)
        #expect(root["model"] as? String == "opus")
        // Nothing to undo the second time.
        #expect(try setup.disable(now: now.addingTimeInterval(6)) == nil)
    }

    @Test func invalidOrChangedSettingsAreNotTouched() throws {
        let dir = try TempDir()
        let setup = setup(dir)
        try writeSettings(setup, "{ not json")
        #expect(throws: ClaudeStatusLineError.invalidSettings(path: setup.settingsFile.path, reason: "not a JSON object")) {
            try setup.plan(now: now)
        }
        guard case .invalidSettings = setup.status() else { Issue.record("expected invalid"); return }
        #expect(try String(contentsOf: setup.settingsFile, encoding: .utf8) == "{ not json")

        try writeSettings(setup, #"{"model": "opus"}"#)
        let plan = try setup.plan(now: now)
        try writeSettings(setup, #"{"model": "sonnet"}"#)
        #expect(throws: ClaudeStatusLineError.changedSinceReview) { try setup.enable(plan) }
        #expect(try settings(setup)["statusLine"] == nil)
        #expect(!FileManager.default.fileExists(atPath: setup.scriptFile.path))

        try writeSettings(setup, #"{"statusLine": {"type": "static", "text": "hi"}}"#)
        #expect(throws: ClaudeStatusLineError.unsupportedStatusLine("static")) { try setup.plan(now: now) }
    }

    @Test func scriptQuotesPathsWithQuotes() throws {
        let dir = try TempDir()
        let usage = dir.url.appendingPathComponent("it's here/claude.json")
        let script = dir.url.appendingPathComponent("s.sh")
        try ClaudeStatusLine.script(usageFile: usage, previousCommand: "echo 'chained'").write(to: script, atomically: true, encoding: .utf8)
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = [script.path]
        let stdin = Pipe()
        let stdout = Pipe()
        process.standardInput = stdin
        process.standardOutput = stdout
        try process.run()
        stdin.fileHandleForWriting.write(Data(#"{"rate_limits":{"five_hour":{"used_percentage":1}}}"#.utf8))
        try stdin.fileHandleForWriting.close()
        let output = String(decoding: stdout.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        process.waitUntilExit()
        #expect(output == "chained\n")
        #expect(FileManager.default.fileExists(atPath: usage.path))
    }
}
