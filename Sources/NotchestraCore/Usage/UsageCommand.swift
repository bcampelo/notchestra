import Foundation

/// Runs a CLI's own usage command (no prompt, no model turn) and returns its stdout or the problem.
struct UsageCommand: Sendable {
    let runner: AgentRunner
    let timeoutSeconds: Int

    func run(_ agent: AgentDefinition, arguments: [String]) async -> Result<String, UsageProblem> {
        // Same executable and environment as the agent, other arguments.
        let command = AgentDefinition(
            id: agent.id, name: agent.name, executable: agent.executable, arguments: arguments,
            timeoutSeconds: timeoutSeconds, environment: agent.environment
        )
        let result: AgentResult
        do {
            result = try await runner.run(command, prompt: "", workingDirectory: FileManager.default.temporaryDirectory)
        } catch AgentRunnerError.executableNotFound(let name) {
            return .failure(.notInstalled(executable: name))
        } catch AgentRunnerError.timedOut(_, let seconds, _) {
            return .failure(.commandFailed("no answer after \(seconds) s"))
        } catch let error as AgentRunnerError {
            return .failure(.commandFailed(error.description))
        } catch {
            return .failure(.commandFailed(String(describing: error)))
        }
        guard result.exitCode == 0 else {
            let line = (result.stderr + "\n" + result.rawOutput).split(separator: "\n")
                .map { ANSI.strip(String($0)).trimmingCharacters(in: .whitespaces) }
                .last { !$0.isEmpty }
            return .failure(.commandFailed(line ?? "exited with code \(result.exitCode)"))
        }
        return .success(result.rawOutput)
    }
}
