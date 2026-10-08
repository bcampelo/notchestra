/// A parsed unified diff of one file, ready to draw with green and red lines.
public struct FileDiff: Sendable, Equatable {
    public struct Line: Sendable, Equatable {
        public enum Kind: Sendable, Equatable {
            case context, added, removed
            /// "\ No newline at end of file"
            case note
        }

        public let kind: Kind
        public let text: String
        /// Line number in the old file (context and removed lines).
        public let oldNumber: Int?
        /// Line number in the new file (context and added lines).
        public let newNumber: Int?

        public init(kind: Kind, text: String, oldNumber: Int?, newNumber: Int?) {
            self.kind = kind
            self.text = text
            self.oldNumber = oldNumber
            self.newNumber = newNumber
        }
    }

    public struct Hunk: Sendable, Equatable {
        /// "@@ -1,3 +1,4 @@ func main()"
        public let header: String
        public let lines: [Line]
    }

    public let path: String
    public let isBinary: Bool
    public let hunks: [Hunk]

    public var additions: Int { hunks.reduce(0) { $0 + $1.lines.filter { $0.kind == .added }.count } }
    public var deletions: Int { hunks.reduce(0) { $0 + $1.lines.filter { $0.kind == .removed }.count } }

    public init(path: String, isBinary: Bool, hunks: [Hunk]) {
        self.path = path
        self.isBinary = isBinary
        self.hunks = hunks
    }

    /// Parses `git diff` output for one file. Headers (`diff --git`, `index`, `---`, `+++`) are skipped.
    public static func parse(_ text: String, path: String) -> FileDiff {
        var hunks: [Hunk] = []
        var header: String?
        var lines: [Line] = []
        var oldLine = 0
        var newLine = 0
        var isBinary = false

        func closeHunk() {
            if let header { hunks.append(Hunk(header: header, lines: lines)) }
            header = nil
            lines = []
        }

        for raw in text.split(separator: "\n", omittingEmptySubsequences: false) {
            let line = String(raw)
            if line.hasPrefix("@@") {
                closeHunk()
                header = line
                (oldLine, newLine) = hunkStarts(line)
                continue
            }
            guard header != nil else {
                if line.hasPrefix("Binary files ") || line == "GIT binary patch" { isBinary = true }
                continue
            }
            if line.hasPrefix("diff --git ") {
                closeHunk()
                continue
            }
            switch line.first {
            case "+":
                lines.append(Line(kind: .added, text: String(line.dropFirst()), oldNumber: nil, newNumber: newLine))
                newLine += 1
            case "-":
                lines.append(Line(kind: .removed, text: String(line.dropFirst()), oldNumber: oldLine, newNumber: nil))
                oldLine += 1
            case " ":
                lines.append(Line(kind: .context, text: String(line.dropFirst()), oldNumber: oldLine, newNumber: newLine))
                oldLine += 1
                newLine += 1
            case "\\":
                lines.append(Line(kind: .note, text: line, oldNumber: nil, newNumber: nil))
            default:
                // Trailing empty line of the output.
                continue
            }
        }
        closeHunk()
        return FileDiff(path: path, isBinary: isBinary, hunks: hunks)
    }

    /// "@@ -12,5 +12,7 @@" → (12, 12). A missing count means 1; "-0,0" means a new file.
    private static func hunkStarts(_ header: String) -> (Int, Int) {
        let fields = header.split(separator: " ")
        func start(_ prefix: Character) -> Int {
            guard let field = fields.first(where: { $0.first == prefix }) else { return 0 }
            return Int(field.dropFirst().split(separator: ",").first ?? "") ?? 0
        }
        return (start("-"), start("+"))
    }
}
