/// Prompt templates for the review-loop workflow (docs/ARQUITETURA.md).
/// Public so the app can show sample prompts in its debug demo.
public enum ReviewLoopPrompts {
    public static func executor(config: ReviewLoopConfig, round: Int, feedback: Verdict?) -> String {
        var lines = header(config)
        if let feedback, round > 1 {
            lines += [
                "A reviewer rejected the previous attempt (round \(round - 1)).",
                "Summary: \(feedback.summary)",
                "Issues to fix:",
                issues(feedback.issues),
                "Fix these issues. Do not redo work that was already accepted.",
            ]
        } else {
            lines.append("Implement the task. When done, briefly summarize what you changed.")
        }
        return lines.joined(separator: "\n")
    }

    public static func reviewer(config: ReviewLoopConfig, baseCommit: String?) -> String {
        let inspect = baseCommit.map {
            "Inspect the changes since commit \($0) (use git diff) and run the checks you need."
        } ?? "Inspect the current state of the files in the working directory and run the checks you need."
        return [
            "You are a strict code reviewer working in: \(config.workingDirectory)",
            "Task given to another agent:",
            config.task,
            "Acceptance criteria:",
            criteria(config.acceptanceCriteria),
            inspect,
            "Do not modify any files.",
            "End your answer with exactly one block in this format:",
            VerdictParser.openMarker,
            #"{"approved": true|false, "summary": "...", "issues": [{"severity": "high|medium|low", "description": "...", "file": "optional"}]}"#,
            VerdictParser.closeMarker,
            "Approve only if every acceptance criterion is met.",
        ].joined(separator: "\n")
    }

    static func reviewerRetry(original: String, error: VerdictParser.ParseError) -> String {
        [
            original,
            "",
            "A previous answer to this request did not end with a valid NOTCHESTRA_VERDICT block (\(error.description)).",
            "Answer again and end with exactly one block in the required format.",
        ].joined(separator: "\n")
    }

    private static func header(_ config: ReviewLoopConfig) -> [String] {
        [
            "You are working in: \(config.workingDirectory)",
            "Task:",
            config.task,
            "Acceptance criteria:",
            criteria(config.acceptanceCriteria),
        ]
    }

    static func criteria(_ items: [String]) -> String {
        items.isEmpty ? "- (none)" : items.map { "- \($0)" }.joined(separator: "\n")
    }

    static func issues(_ items: [Verdict.Issue]) -> String {
        guard !items.isEmpty else { return "- (no specific issues listed)" }
        return items.map { issue in
            let file = issue.file.map { " (\($0))" } ?? ""
            return "- [\(issue.severity.rawValue)] \(issue.description)\(file)"
        }.joined(separator: "\n")
    }
}
