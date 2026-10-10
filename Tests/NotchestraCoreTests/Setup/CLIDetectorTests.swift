import Foundation
import Testing
@testable import NotchestraCore

/// Fake `kiro-cli`, `claude`, `codex`, `agy` and `cursor-agent` in a temporary PATH. No real CLI runs.
@Suite struct CLIDetectorTests {
    /// A folder of fake executables, each a small shell script answering by its arguments.
    final class FakeBin {
        let dir: TempDir
        init() throws { dir = try TempDir() }

        var searchPath: String { "\(dir.url.path):/usr/bin:/bin" }

        /// `body` is a bash `case "$*" in ... esac` branch list.
        func add(_ name: String, _ body: String) throws {
            let url = dir.file(name)
            try "#!/bin/bash\ncase \"$*\" in\n\(body)\n*) echo \"unknown: $*\" >&2; exit 64 ;;\nesac\n"
                .write(to: url, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
        }

        func detector(timeout: Int = 5) -> CLIDetector {
            CLIDetector(searchPath: searchPath, timeoutSeconds: timeout, runner: AgentRunner(killGracePeriod: .milliseconds(300), path: { [searchPath] in searchPath }))
        }
    }

    static let kiroModels = #"{"models":[{"model_id":"auto","rate_multiplier":1.0},{"model_id":"claude-opus-5"},{"model_id":"claude-sonnet-5"}]}"#

    /// The four verified CLIs logged in, cursor-agent installed, aider, opencode and amp missing.
    static func loggedIn() throws -> FakeBin {
        let bin = try FakeBin()
        try bin.add("kiro-cli", """
        "--version") echo "kiro-cli 2.29.0" ;;
        "whoami") echo "Logged in with IAM Identity Center"; echo "Email: someone@example.com" ;;
        "chat --list-models --format json") echo '\(kiroModels)' ;;
        """)
        try bin.add("claude", """
        "--version") echo "2.1.295 (Claude Code)" ;;
        "auth status --json") echo '{"loggedIn": true, "authMethod": "claude.ai", "email": "someone@example.com", "subscriptionType": "pro"}' ;;
        """)
        try bin.add("codex", """
        "--version") echo "codex-cli 0.162.0" ;;
        "login status") echo "Logged in using ChatGPT" ;;
        """)
        try bin.add("agy", """
        "--version") echo "1.3.3" ;;
        "models") echo "Fetching available models..."; printf 'gemini-3.8-flash-medium\\tGemini 3.8 Flash (Medium)\\ngemini-3.1-pro-high\\tGemini 3.1 Pro (High)\\n' ;;
        """)
        try bin.add("cursor-agent", """
        "--version") echo "2026.09.30" ;;
        """)
        return bin
    }

    @Test func findsTheInstalledCLIsWithVersionLoginAndModels() async throws {
        let bin = try Self.loggedIn()
        let found = await bin.detector().detect()
        #expect(found.map(\.cli.id) == KnownCLI.all.map(\.id))
        let byId = Dictionary(uniqueKeysWithValues: found.map { ($0.id, $0) })

        let kiro = try #require(byId["kiro"])
        #expect(kiro.path == bin.dir.file("kiro-cli").path)
        #expect(kiro.version == "kiro-cli 2.29.0")
        #expect(kiro.login == .loggedIn(detail: nil))
        #expect(kiro.models == ["auto", "claude-opus-5", "claude-sonnet-5"])
        #expect(kiro.light == .ready)
        #expect(kiro.isSuggested)

        let claude = try #require(byId["claude"])
        #expect(claude.version == "2.1.295 (Claude Code)")
        // The detail never shows the e-mail.
        #expect(claude.login == .loggedIn(detail: "claude.ai · pro"))
        #expect(claude.models == nil)

        #expect(byId["codex"]?.login == .loggedIn(detail: "Logged in using ChatGPT"))
        #expect(byId["codex"]?.version == "codex-cli 0.162.0")

        let agy = try #require(byId["agy"])
        #expect(agy.login == .loggedIn(detail: nil))
        #expect(agy.models == ["gemini-3.8-flash-medium", "gemini-3.1-pro-high"])

        // Installed, but its arguments were not checked here: shown, not picked.
        let cursor = try #require(byId["cursor"])
        #expect(cursor.isInstalled)
        #expect(cursor.version == "2026.09.30")
        #expect(cursor.login == .notChecked)
        #expect(cursor.light == .attention)
        #expect(!cursor.isSuggested)
        #expect(!cursor.isSelectable)

        for id in ["aider", "opencode", "amp"] {
            #expect(byId[id]?.login == .notInstalled)
            #expect(byId[id]?.light == .off)
            #expect(byId[id]?.isSuggested == false)
        }
    }

    @Test func loggedOutCLIsAreFoundButNotSuggested() async throws {
        let bin = try FakeBin()
        try bin.add("kiro-cli", """
        "--version") echo "kiro-cli 2.29.0" ;;
        "whoami") echo "Not logged in, please log in with kiro-cli login" >&2; exit 1 ;;
        "chat --list-models --format json") echo "error: not logged in" >&2; exit 1 ;;
        """)
        try bin.add("claude", """
        "--version") echo "2.1.295 (Claude Code)" ;;
        "auth status --json") echo '{"loggedIn": false}'; exit 1 ;;
        """)
        try bin.add("codex", """
        "--version") echo "codex-cli 0.162.0" ;;
        "login status") echo "Not logged in"; exit 1 ;;
        """)
        try bin.add("agy", """
        "--version") echo "1.3.3" ;;
        "models") echo "Fetching available models..."; echo "error: could not reach the server" >&2; exit 1 ;;
        """)
        let byId = Dictionary(uniqueKeysWithValues: await bin.detector().detect().map { ($0.id, $0) })
        #expect(byId["kiro"]?.login == .loggedOut(detail: "Not logged in, please log in with kiro-cli login"))
        #expect(byId["kiro"]?.models == nil)
        #expect(byId["claude"]?.login == .loggedOut(detail: nil))
        #expect(byId["codex"]?.login == .loggedOut(detail: "Not logged in"))
        // agy does not say whether it is logged out or offline.
        #expect(byId["agy"]?.login == .unknown(detail: "error: could not reach the server"))
        for id in ["kiro", "claude", "codex"] {
            #expect(byId[id]?.light == .attention)
            #expect(byId[id]?.isSuggested == false)
            #expect(byId[id]?.isSelectable == true)
        }
        // Unknown is not a "no": it stays suggested.
        #expect(byId["agy"]?.isSuggested == true)
    }

    @Test func aCLIThatHangsTimesOutWithoutHoldingTheOthers() async throws {
        let bin = try FakeBin()
        try bin.add("codex", """
        "--version") echo "codex-cli 0.162.0" ;;
        "login status") sleep 30 ;;
        """)
        try bin.add("claude", """
        "--version") echo "2.1.295 (Claude Code)" ;;
        "auth status --json") echo '{"loggedIn": true}' ;;
        """)
        let clock = ContinuousClock()
        let start = clock.now
        // 6 s: under a loaded test run the quick answers can take a few seconds too.
        let byId = Dictionary(uniqueKeysWithValues: await bin.detector(timeout: 6).detect().map { ($0.id, $0) })
        #expect(clock.now - start < .seconds(20))
        #expect(byId["codex"]?.login == .unknown(detail: "no answer after 6 s"))
        #expect(byId["codex"]?.version == "codex-cli 0.162.0")
        #expect(byId["claude"]?.login == .loggedIn(detail: nil))
    }

    @Test func versionIsNilWhenTheFlagFails() async throws {
        let bin = try FakeBin()
        try bin.add("claude", """
        "auth status --json") echo '{"loggedIn": true}' ;;
        """)
        let claude = await bin.detector().detect(try #require(KnownCLI.all.first { $0.id == "claude" }))
        #expect(claude.isInstalled)
        #expect(claude.version == nil)
    }

    @Test func modelListsSkipProseAndBrokenOutput() {
        typealias Output = CLIDetector.Output
        let agy = Output(exitCode: 0, stdout: "Fetching available models...\ngemini-3.1-pro-high\tGemini 3.1 Pro\nclaude-sonnet-4-6\tClaude\n", stderr: "")
        #expect(CLIDetector.parseModels(agy, format: .firstColumn) == ["gemini-3.1-pro-high", "claude-sonnet-4-6"])
        #expect(CLIDetector.parseModels(Output(exitCode: 0, stdout: "Fetching available models...\n", stderr: ""), format: .firstColumn) == nil)
        #expect(CLIDetector.parseModels(Output(exitCode: 0, stdout: "not json", stderr: ""), format: .kiroJSON) == nil)
        #expect(CLIDetector.parseModels(Output(exitCode: 1, stdout: Self.kiroModels, stderr: ""), format: .kiroJSON) == nil)
        #expect(CLIDetector.parseModels(Output(exitCode: 0, stdout: Self.kiroModels, stderr: ""), format: .kiroJSON)?.count == 3)
    }

    @Test func knownCLIOfAnAgentUsesTheExecutableName() {
        let agent = AgentDefinition(id: "x", name: "x", executable: "/opt/homebrew/bin/codex", arguments: ["{prompt}"], timeoutSeconds: 1)
        #expect(KnownCLI.of(agent)?.id == "codex")
        #expect(KnownCLI.of(AgentDefinition(id: "y", name: "y", executable: "my-tool", arguments: [], timeoutSeconds: 1)) == nil)
        // Only the four CLIs checked on this machine go into agents.json.
        #expect(KnownCLI.all.filter(\.verified).map(\.executable) == ["kiro-cli", "claude", "codex", "agy"])
        #expect(KnownCLI.all.filter { !$0.verified }.map(\.executable) == ["cursor-agent", "aider", "opencode", "amp"])
    }
}
