/// Prompt of the review-once workflow (docs/ARQUITETURA.md). Same verdict block as the review loop.
public enum ReviewOncePrompts {
    public static func reviewer(config: ReviewOnceConfig) -> String {
        let inspect = switch config.scope {
        case .uncommitted:
            "Inspect the uncommitted changes (use git status and git diff HEAD, and read the untracked files) and run the checks you need."
        case .commits(let base):
            "Inspect the commits since \(base) (use git log \(base)..HEAD and git diff \(base) HEAD) and run the checks you need."
        }
        return [
            "You are a strict code reviewer working in: \(config.workingDirectory)",
            "Task the developer worked on:",
            config.task,
            "Acceptance criteria:",
            ReviewLoopPrompts.criteria(config.acceptanceCriteria),
            inspect,
            "Do not modify any files.",
            "End your answer with exactly one block in this format:",
            VerdictParser.openMarker,
            #"{"approved": true|false, "summary": "...", "issues": [{"severity": "high|medium|low", "description": "...", "file": "optional"}]}"#,
            VerdictParser.closeMarker,
            ReviewLoopPrompts.verdictLanguage,
            config.acceptanceCriteria.isEmpty
                ? "Approve only if the changes do what the task asks and nothing is broken."
                : "Approve only if every acceptance criterion is met.",
        ].joined(separator: "\n")
    }
}
