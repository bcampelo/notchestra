#if DEBUG
import Foundation
import NotchestraCore

/// Debug only: agents page for the snapshots. agents.json is written to the demo's temporary folder;
/// lookups, versions and tests are fake (the CLIs do not exist on this Mac and no agent is called).
@MainActor
enum DemoAgents {
    static let catalogJSON = """
    {
      "agents": [
        {
          "id": "kiro", "name": "Kiro", "executable": "kiro-cli",
          "arguments": ["chat", "--no-interactive", "--trust-all-tools", "{prompt}"],
          "output": {"format": "text"}, "timeoutSeconds": 1800
        },
        {
          "id": "claude", "name": "Claude Code", "executable": "claude",
          "arguments": ["-p", "{prompt}", "--output-format", "json", "--allowedTools", "Read,Grep,Glob,Bash", "--disallowedTools", "Edit,Write,NotebookEdit"],
          "output": {"format": "json", "textPath": "result", "errorPath": "is_error", "permissionDenialsPath": "permission_denials"},
          "timeoutSeconds": 900
        },
        {
          "id": "codex", "name": "ChatGPT (Codex)", "executable": "codex",
          "arguments": ["exec", "--sandbox", "read-only", "{prompt}"],
          "output": {"format": "text"}, "timeoutSeconds": 900
        },
        {
          "id": "gemini", "name": "Gemini (Antigravity CLI)", "executable": "agy",
          "arguments": ["-p", "{prompt}", "--output-format", "json", "--dangerously-skip-permissions"],
          "output": {"format": "json", "textPath": "response", "permissionDenialsPath": "denied_actions"}, "timeoutSeconds": 900
        }
      ]
    }
    """

    static let availability: [String: AgentAvailability] = [
        "kiro": .installed(path: "/Users/breno/.local/bin/kiro-cli"),
        "claude": .installed(path: "/opt/homebrew/bin/claude"),
        "codex": .notFound,
        "gemini": .installed(path: "/Users/breno/.local/bin/agy"),
    ]

    static let versions: [String: String] = [
        "kiro": "kiro-cli 1.19.4",
        "claude": "2.0.14 (Claude Code)",
    ]

    static let checks: [String: AgentCheck.Result] = [
        "kiro": .responded(reply: "OK", seconds: 6.4),
        "claude": .failed(
            exitCode: 1,
            message: #"Failed to authenticate. API Error: 401 {"type":"error","error":{"type":"authentication_error","message":"OAuth token has expired. Please obtain a new token or refresh your existing token."}}"#
        ),
        "codex": .notFound(executable: "codex"),
    ]

    /// Points the agents page of `model` at a fake agents.json.
    static func configure(_ model: MainWindowModel, root: URL) {
        let url = root.appendingPathComponent("agents.json")
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try? catalogJSON.write(to: url, atomically: true, encoding: .utf8)

        let agents = model.agents
        agents.url = url
        agents.checkLogURL = nil
        let availability = availability
        agents.availabilityProvider = { _ in availability }
        let versions = versions
        agents.versionProvider = { versions[$0.id] }
        let checks = checks
        // Gemini never answers, to show the test running.
        agents.checkProvider = { agent in
            if let result = checks[agent.id] { return result }
            try await Task.sleep(for: .seconds(3600))
            return .timedOut(seconds: 900)
        }
        agents.onSaved = { [weak run = model.run] catalog in run?.setCatalog(catalog) }
    }

    /// Switches the page to an agents.json with a typo (a timeout written as text).
    static func useBrokenFile(_ agents: AgentsModel) {
        let url = agents.url.deletingLastPathComponent().appendingPathComponent("agents-broken.json")
        let json = catalogJSON.replacingOccurrences(of: #""timeoutSeconds": 1800"#, with: #""timeoutSeconds": "30 min""#)
        try? json.write(to: url, atomically: true, encoding: .utf8)
        agents.url = url
        agents.checkLogURL = nil
    }
}
#endif
