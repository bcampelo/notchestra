/// One file changed between two commits, with its line counts (`git diff --numstat`).
public struct ChangedFile: Sendable, Equatable, Identifiable {
    public enum Status: String, Sendable, Equatable {
        case added, modified, deleted, other
    }

    public let path: String
    public let status: Status
    /// Nil for binary files.
    public let additions: Int?
    public let deletions: Int?

    public var id: String { path }
    public var isBinary: Bool { additions == nil }

    public init(path: String, status: Status, additions: Int?, deletions: Int?) {
        self.path = path
        self.status = status
        self.additions = additions
        self.deletions = deletions
    }

    /// Joins `git diff --numstat -z --no-renames` and `git diff --name-status -z --no-renames`.
    /// Order follows numstat (git sorts by path).
    public static func parse(numstat: String, nameStatus: String) -> [ChangedFile] {
        var statuses: [String: Status] = [:]
        let parts = nameStatus.split(separator: "\0", omittingEmptySubsequences: true).map(String.init)
        var index = 0
        while index + 1 < parts.count {
            let code = parts[index].first
            statuses[parts[index + 1]] = switch code {
            case "A": .added
            case "M": .modified
            case "D": .deleted
            default: .other
            }
            index += 2
        }

        return numstat.split(separator: "\0", omittingEmptySubsequences: true).compactMap { entry in
            let fields = entry.split(separator: "\t", maxSplits: 2, omittingEmptySubsequences: false)
            guard fields.count == 3 else { return nil }
            let path = String(fields[2])
            return ChangedFile(
                path: path, status: statuses[path] ?? .modified,
                additions: Int(fields[0]), deletions: Int(fields[1])
            )
        }
    }
}
