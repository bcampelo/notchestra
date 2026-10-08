import Foundation

/// What the diff view draws: one row per hunk header and per line, capped so a huge diff
/// (a generated file, a lockfile) does not freeze the window.
public struct DiffRows: Sendable, Equatable {
    public enum Row: Sendable, Equatable, Identifiable {
        /// `range` is "@@ -1,4 +1,5 @@"; `context` is what git prints after it (the enclosing function), may be empty.
        case hunk(id: Int, range: String, context: String)
        case line(id: Int, FileDiff.Line)

        public var id: Int {
            switch self {
            case .hunk(let id, _, _), .line(let id, _): id
            }
        }
    }

    public static let defaultLimit = 5_000

    public let rows: [Row]
    /// Diff lines left out by the limit.
    public let hiddenLines: Int
    /// Digits of the largest line number, to size the number columns.
    public let numberDigits: Int

    public var isEmpty: Bool { rows.isEmpty }

    public init(_ diff: FileDiff, limit: Int = DiffRows.defaultLimit) {
        var rows: [Row] = []
        var shown = 0
        var hidden = 0
        var largest = 0
        var nextId = 0
        for hunk in diff.hunks {
            guard shown < limit else {
                hidden += hunk.lines.count
                continue
            }
            let (range, context) = Self.split(hunk.header)
            rows.append(.hunk(id: nextId, range: range, context: context))
            nextId += 1
            for line in hunk.lines {
                guard shown < limit else {
                    hidden += 1
                    continue
                }
                rows.append(.line(id: nextId, line))
                nextId += 1
                shown += 1
                largest = max(largest, line.oldNumber ?? 0, line.newNumber ?? 0)
            }
        }
        self.rows = rows
        hiddenLines = hidden
        numberDigits = max(String(largest).count, 2)
    }

    /// "@@ -1,4 +1,5 @@ struct X {" → ("@@ -1,4 +1,5 @@", "struct X {").
    static func split(_ header: String) -> (range: String, context: String) {
        guard header.hasPrefix("@@"),
              let close = header.range(of: "@@", range: header.index(header.startIndex, offsetBy: 2)..<header.endIndex)
        else { return (header, "") }
        let range = String(header[..<close.upperBound])
        let context = header[close.upperBound...].trimmingCharacters(in: .whitespaces)
        return (range, context)
    }
}
