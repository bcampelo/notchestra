import Foundation

/// Resolves the user's PATH as seen by an interactive login shell.
///
/// GUI apps on macOS do not inherit the shell PATH, so CLIs installed via nvm,
/// Homebrew or `~/.local/bin` are not found. `-l` alone is not enough because
/// those entries usually live in `.zshrc`, which only interactive shells read.
public actor LoginShell {
    public static let shared = LoginShell()

    private static let startMarker = "__NOTCHESTRA_PATH_START__"
    private static let endMarker = "__NOTCHESTRA_PATH_END__"

    private var cached: String?

    public init() {}

    /// Resolved PATH, computed once per instance. A result produced while the task was cancelled is not cached.
    public func path() async -> String {
        if let cached { return cached }
        let resolved = await Self.resolve()
        if !Task.isCancelled { cached = resolved }
        return resolved
    }

    static func resolve(shell: String = "/bin/zsh", timeout: Duration = .seconds(10)) async -> String {
        let current = ProcessInfo.processInfo.environment["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin"
        let fallbackExtras = ["/opt/homebrew/bin", "/usr/local/bin", "\(NSHomeDirectory())/.local/bin"]
        let command = "printf '%s%s%s' '\(startMarker)' \"$PATH\" '\(endMarker)'"

        let agent = AgentDefinition(
            id: "login-shell", name: "Login shell", executable: shell,
            arguments: ["-ilc", command],
            timeoutSeconds: Int(timeout.components.seconds)
        )
        // Uses a fixed PATH to avoid recursion; the shell builds its own.
        let runner = AgentRunner(killGracePeriod: .seconds(1), path: { current })
        if let result = try? await runner.run(agent, prompt: "", workingDirectory: URL(fileURLWithPath: NSHomeDirectory())),
           let shellPath = extractPath(from: result.rawOutput), !shellPath.isEmpty {
            return merge(shellPath, current)
        }
        return merge(current, fallbackExtras.joined(separator: ":"))
    }

    static func extractPath(from output: String) -> String? {
        guard let start = output.range(of: startMarker, options: .backwards),
              let end = output.range(of: endMarker, range: start.upperBound..<output.endIndex)
        else { return nil }
        return String(output[start.upperBound..<end.lowerBound])
    }

    /// Joins PATH strings keeping the first occurrence of each directory.
    static func merge(_ paths: String...) -> String {
        var seen = Set<String>()
        var result: [String] = []
        for entry in paths.flatMap({ $0.split(separator: ":").map(String.init) }) where !entry.isEmpty {
            if seen.insert(entry).inserted { result.append(entry) }
        }
        return result.joined(separator: ":")
    }
}
