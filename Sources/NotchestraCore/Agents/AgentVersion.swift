import Foundation

/// Reads `<executable> --version`, for the agents page. Not every CLI has the flag, so any failure
/// (exit code, timeout, no output) just means "no version".
public enum AgentVersion {
    public static let argument = "--version"
    /// Longest version line kept.
    static let lengthLimit = 80

    /// First line printed by `--version` (stdout, or stderr when stdout is empty), or nil.
    public static func read(
        _ agent: AgentDefinition,
        runner: AgentRunner = AgentRunner(killGracePeriod: .seconds(1)),
        timeoutSeconds: Int = 10
    ) async -> String? {
        let command = AgentDefinition(
            id: agent.id, name: agent.name, executable: agent.executable, arguments: [argument],
            output: .text, timeoutSeconds: timeoutSeconds, environment: agent.environment
        )
        let directory = URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true)
        guard let result = try? await runner.run(command, prompt: "", workingDirectory: directory),
              result.exitCode == 0
        else { return nil }
        return parse(stdout: result.rawOutput, stderr: result.stderr)
    }

    static func parse(stdout: String, stderr: String) -> String? {
        let line = firstLine(ANSI.strip(stdout)) ?? firstLine(ANSI.strip(stderr))
        guard let line else { return nil }
        guard line.count > lengthLimit else { return line }
        return String(line.prefix(lengthLimit - 1)) + "…"
    }

    private static func firstLine(_ text: String) -> String? {
        text.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .first { !$0.isEmpty }
    }
}
