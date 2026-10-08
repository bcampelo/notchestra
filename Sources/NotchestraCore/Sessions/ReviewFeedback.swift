import Foundation

/// Text that "Colar no terminal" writes into the session after a rejected review: the summary and
/// the issues, ready for the agent to fix. It never submits: the user reviews it and presses Enter.
///
/// - With bracketed paste on (`ESC[?2004h`, used by claude and kiro-cli), the text goes as one
///   paste, one item per line. The program takes the newlines as part of the message.
/// - Without it, a newline would submit the line, so everything goes on a single line.
///
/// The verdict comes from another agent's output, so control characters are removed from it. An
/// `ESC[201~` in the summary would end the paste early, and a carriage return would press Enter.
public enum ReviewFeedback {
    public static func lines(_ verdict: Verdict) -> [String] {
        var lines = ["A reviewer rejected the changes.", "Summary: \(clean(verdict.summary))"]
        if verdict.issues.isEmpty {
            lines.append("No specific issues were listed.")
        } else {
            lines.append("Issues to fix:")
            for issue in verdict.issues {
                let file = issue.file.map(clean).flatMap { $0.isEmpty ? nil : " (\($0))" } ?? ""
                lines.append("- [\(issue.severity.rawValue)] \(clean(issue.description))\(file)")
            }
        }
        lines.append("Fix these issues. Do not redo work that was already accepted.")
        return lines
    }

    /// Several lines, for a bracketed paste.
    public static func text(_ verdict: Verdict) -> String {
        lines(verdict).joined(separator: "\n")
    }

    /// One line, for programs without bracketed paste. The list items are joined with "; ".
    public static func singleLine(_ verdict: Verdict) -> String {
        let all = lines(verdict)
        guard let start = all.firstIndex(of: "Issues to fix:") else { return all.joined(separator: " ") }
        let head = all[..<start].joined(separator: " ")
        let items = all[(start + 1)..<(all.count - 1)].map { item in
            var text = String(item.dropFirst(2))
            while text.hasSuffix(".") || text.hasSuffix(";") { text.removeLast() }
            return text
        }.joined(separator: "; ")
        return "\(head) Issues to fix: \(items). \(all[all.count - 1])"
    }

    /// Exactly what is written to the terminal. Never ends with a carriage return.
    public static func payload(_ verdict: Verdict, bracketedPaste: Bool) -> String {
        bracketedPaste ? "\u{1B}[200~" + text(verdict) + "\u{1B}[201~" : singleLine(verdict)
    }

    /// Newlines and tabs become spaces; other control characters (ESC, CR, DEL, C1) are dropped.
    static func clean(_ text: String) -> String {
        var result = ""
        for scalar in text.unicodeScalars {
            switch scalar.value {
            case 0x0A, 0x0D, 0x09: result.append(" ")
            case 0x00..<0x20, 0x7F, 0x80..<0xA0: continue
            default: result.unicodeScalars.append(scalar)
            }
        }
        return result.split(separator: " ", omittingEmptySubsequences: true).joined(separator: " ")
    }
}
