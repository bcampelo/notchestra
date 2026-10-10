/// Service errors of the agent CLI itself (its backend was down, overloaded or cut the connection),
/// as opposed to the agent failing at the task. The review-loop waits and repeats the same call
/// instead of ending the run (`RunContext.transientRetry`).
public enum TransientAgentError {
    /// Lowercased pieces of the messages the CLIs print for these errors.
    public static let patterns: [String] = [
        "dispatch failure",
        "internal error",
        "internal server error",
        "rate limit",
        "rate_limit",
        "ratelimit",
        "too many requests",
        "overloaded",
        "service unavailable",
        "temporarily unavailable",
        "bad gateway",
        "gateway timeout",
        "connection reset",
        "connection refused",
        "connection closed",
        "connection error",
        "connection lost",
        "network error",
        "econnreset",
        "etimedout",
        "socket hang up",
    ]

    /// Lines of stdout and bytes of stderr looked at, from the end. A service error is the last
    /// thing a CLI prints; older lines may quote anything (a test log saying "internal error").
    static let stdoutLines = 5
    static let stderrCharacters = 4_000

    /// The pattern found in what a failed agent printed last, or nil. Only failed results count.
    public static func match(_ result: AgentResult) -> String? {
        guard result.failed else { return nil }
        let tail = result.text.split(whereSeparator: \.isNewline).suffix(stdoutLines).joined(separator: "\n")
        let texts = [result.failureMessage ?? "", String(result.stderr.suffix(stderrCharacters)), tail]
        return match(texts.joined(separator: "\n"))
    }

    public static func match(_ text: String) -> String? {
        let lower = text.lowercased()
        return patterns.first { lower.contains($0) }
    }
}
