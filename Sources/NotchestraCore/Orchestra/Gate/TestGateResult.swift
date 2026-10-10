import Foundation

/// What the test gate found on the integration branch. Stored in the orchestra's events, shown in
/// the summary card and in the pull request.
public struct TestGateResult: Codable, Sendable, Equatable {
    public enum Status: String, Codable, Sendable {
        case passed
        /// The command exited with something other than 0.
        case failed
        /// It could not run: the program is not installed, it timed out or could not start.
        case couldNotRun
        /// No test command was detected nor configured: \"sem testes\".
        case noTests
        /// Turned off for this orchestra.
        case skipped
    }

    public var status: Status
    public var command: TestCommand?
    public var exitCode: Int32?
    public var durationSeconds: Double
    /// Last lines of stdout and stderr together (`TestGate.tailLines`), for the correction task and
    /// the screens. The whole output goes to `tests/<n>.log` in the orchestra folder.
    public var outputTail: [String]
    /// Why it could not run.
    public var detail: String?
    /// 0 after the plan, N after the correction wave N.
    public var wave: Int

    public init(
        status: Status, command: TestCommand? = nil, exitCode: Int32? = nil, durationSeconds: Double = 0,
        outputTail: [String] = [], detail: String? = nil, wave: Int = 0
    ) {
        self.status = status
        self.command = command
        self.exitCode = exitCode
        self.durationSeconds = durationSeconds
        self.outputTail = outputTail
        self.detail = detail
        self.wave = wave
    }

    /// Passed, or there was nothing to check: the orchestra goes on.
    public var letsThrough: Bool { status == .passed || status == .noTests || status == .skipped }

    /// The last line that says something (`Test run with 12 tests passed`, `FAILED (failures=1)`).
    public var lastLine: String? {
        outputTail.last { !$0.trimmingCharacters(in: .whitespaces).isEmpty }?.trimmingCharacters(in: .whitespaces)
    }

    /// One line in English for the CLI and the maestro's prompt.
    public var description: String {
        let command = command?.display ?? "tests"
        let time = String(format: "%.0f s", durationSeconds)
        switch status {
        case .passed: return "\(command) passed in \(time)."
        case .failed: return "\(command) failed with code \(exitCode ?? 1) in \(time)."
        case .couldNotRun: return "\(command) could not run: \(detail ?? "unknown error")."
        case .noTests: return "No tests found in the project."
        case .skipped: return "Tests were turned off for this orchestra."
        }
    }
}
