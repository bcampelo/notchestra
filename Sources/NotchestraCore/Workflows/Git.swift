import Foundation

/// Minimal git wrapper that runs through `AgentRunner`, so it gets the same PATH, null stdin and timeout rules.
struct Git: Sendable {
    let runner: AgentRunner
    let directory: URL

    @discardableResult
    func run(_ arguments: [String]) async throws -> String {
        try await runRaw(arguments).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Untrimmed stdout (leading spaces matter for `status --porcelain`).
    func runRaw(_ arguments: [String]) async throws -> String {
        let command = AgentDefinition(
            id: "git", name: "git", executable: "git", arguments: arguments, timeoutSeconds: 120,
            environment: ["GIT_TERMINAL_PROMPT": "0"]
        )
        let stderr = Collector()
        let result: AgentResult
        do {
            result = try await runner.run(command, prompt: "", workingDirectory: directory) { line in
                if line.stream == .stderr { stderr.append(line.text) }
            }
        } catch let error as AgentRunnerError {
            throw ReviewLoopError.gitFailed(command: "git " + arguments.joined(separator: " "), output: error.description)
        }
        guard result.exitCode == 0 else {
            let output = (stderr.lines + [result.rawOutput]).joined(separator: "\n")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            throw ReviewLoopError.gitFailed(command: "git " + arguments.joined(separator: " "), output: output)
        }
        return result.rawOutput
    }

    func isRepository() async throws -> Bool {
        do {
            return try await run(["rev-parse", "--is-inside-work-tree"]) == "true"
        } catch is ReviewLoopError {
            return false
        }
    }

    func headCommit() async throws -> String? {
        do {
            return try await run(["rev-parse", "--verify", "HEAD"])
        } catch is ReviewLoopError {
            return nil
        }
    }

    /// Paths reported by `git status --porcelain`, including untracked files, minus `ignored`.
    func dirtyFiles(ignoring ignored: IgnoredPaths = .none) async throws -> [String] {
        let paths = try await runRaw(["status", "--porcelain"]).split(separator: "\n").map { String($0.dropFirst(3)) }
        return ignored.removing(from: paths)
    }

    /// `git add -A` of everything except the ignored paths.
    func addAll(ignoring ignored: IgnoredPaths) async throws {
        try await run(["add", "-A", "--", ":/"] + ignored.excludePathspecs)
    }

    private final class Collector: @unchecked Sendable {
        private let lock = NSLock()
        private var _lines: [String] = []
        func append(_ line: String) { lock.withLock { _lines.append(line) } }
        var lines: [String] { lock.withLock { _lines } }
    }
}
