import Foundation

/// One commit of `git log`, as the base commit picker shows it.
public struct CommitSummary: Sendable, Equatable, Identifiable, Hashable {
    public let hash: String
    public let shortHash: String
    public let subject: String
    public let date: Date?

    public var id: String { hash }

    public init(hash: String, shortHash: String, subject: String, date: Date?) {
        self.hash = hash
        self.shortHash = shortHash
        self.subject = subject
        self.date = date
    }

    /// Parses `git log --format=%H%x1f%h%x1f%s%x1f%cI%x1e`.
    public static func parse(_ log: String) -> [CommitSummary] {
        let formatter = ISO8601DateFormatter()
        return log.split(separator: "\u{1E}").compactMap { entry in
            let fields = entry.trimmingCharacters(in: .whitespacesAndNewlines)
                .split(separator: "\u{1F}", omittingEmptySubsequences: false).map(String.init)
            guard fields.count == 4, !fields[0].isEmpty else { return nil }
            return CommitSummary(hash: fields[0], shortHash: fields[1], subject: fields[2], date: formatter.date(from: fields[3]))
        }
    }
}
