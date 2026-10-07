/// Structured answer from a reviewer agent.
public struct Verdict: Codable, Sendable, Equatable {
    public let approved: Bool
    public let summary: String
    public let issues: [Issue]

    public init(approved: Bool, summary: String, issues: [Issue]) {
        self.approved = approved
        self.summary = summary
        self.issues = issues
    }

    public struct Issue: Codable, Sendable, Equatable {
        public let severity: Severity
        public let description: String
        public let file: String?

        public init(severity: Severity, description: String, file: String? = nil) {
            self.severity = severity
            self.description = description
            self.file = file
        }
    }

    public enum Severity: String, Codable, Sendable {
        case high, medium, low
    }
}
