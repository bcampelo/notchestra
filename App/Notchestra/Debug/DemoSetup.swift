#if DEBUG
import Foundation
import NotchestraCore

/// The first use assistant for the snapshots: what the detector finds on a Mac with the four
/// verified CLIs (Codex logged out, Cursor CLI installed without checked arguments), files in a
/// temporary folder with an older agents.json, and a Claude settings.json that is not the real one.
@MainActor
enum DemoSetup {
    static func model(step: SetupWizardModel.Step) -> SetupWizardModel {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("notchestra-demo-setup-\(UUID().uuidString)", isDirectory: true)
        let support = root.appendingPathComponent("Application Support/Notchestra", isDirectory: true)
        try? FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)
        // An agents.json from before: the summary shows it is copied first.
        try? Data(#"{"agents": []}"#.utf8).write(to: support.appendingPathComponent("agents.json"))
        let settings = root.appendingPathComponent(".claude/settings.json")
        try? FileManager.default.createDirectory(at: settings.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? Data(#"{"model": "opus"}"#.utf8).write(to: settings)
        let limits = ClaudeLimitsModel(setup: ClaudeStatusLineSetup(
            settingsFile: settings,
            scriptFile: support.appendingPathComponent("bin/claude-statusline.sh"),
            usageFile: support.appendingPathComponent("usage/claude.json"),
            stateFile: support.appendingPathComponent("usage/claude-statusline-setup.json"),
            backupDirectory: support.appendingPathComponent("backups")
        ))
        let model = SetupWizardModel(claudeLimits: limits, files: SetupFiles(directory: support))
        model.settingsURL = nil
        model.displayDirectory = "~/Library/Application Support/Notchestra"
        model.demoURL = DemoProject.defaultURL
        model.apply(detections)
        switch step {
        case .agents:
            break
        case .files:
            model.goToFiles()
        case .demo:
            model.goToFiles()
            model.write()
        }
        return model
    }

    static var detections: [CLIDetection] {
        func cli(_ id: String) -> KnownCLI { KnownCLI.all.first { $0.id == id }! }
        let bin = "\(DemoFixtures.home)/.local/bin"
        return [
            CLIDetection(cli: cli("kiro"), path: "\(bin)/kiro-cli", version: "kiro-cli 2.29.0", login: .loggedIn(detail: nil),
                         models: ["auto", "claude-opus-5.5", "claude-sonnet-5.5", "claude-opus-5", "claude-sonnet-5", "claude-haiku-4.5"]),
            CLIDetection(cli: cli("claude"), path: "\(bin)/claude", version: "2.1.295 (Claude Code)",
                         login: .loggedIn(detail: "claude.ai · pro")),
            CLIDetection(cli: cli("codex"), path: "/opt/homebrew/bin/codex", version: "codex-cli 0.162.0",
                         login: .loggedOut(detail: "Not logged in")),
            CLIDetection(cli: cli("agy"), path: "\(bin)/agy", version: "1.3.3", login: .loggedIn(detail: nil),
                         models: ["gemini-3.8-flash-high", "gemini-3.8-flash-medium", "gemini-3.1-pro-high", "gemini-3.1-pro-low"]),
            CLIDetection(cli: cli("cursor"), path: "\(bin)/cursor-agent", version: "2026.09.30", login: .notChecked),
            CLIDetection(cli: cli("aider"), path: nil, version: nil, login: .notInstalled),
            CLIDetection(cli: cli("opencode"), path: nil, version: nil, login: .notInstalled),
            CLIDetection(cli: cli("amp"), path: nil, version: nil, login: .notInstalled),
        ]
    }
}
#endif
