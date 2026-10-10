/// Turns the issues of a rejected final review into correction tasks.
///
/// Issues about the same file become one task, so two tasks of the same wave never edit the same
/// file at the same time. Issues without a file go together in one more task. Tasks of a wave do
/// not depend on each other. Ids are `w<wave>-<n>` (`w1-1`), unique across waves.
public enum CorrectionWave {
    public static func tasks(from verdict: Verdict, wave: Int) -> [ScoreTask] {
        var groups: [(file: String?, issues: [Verdict.Issue])] = []
        for issue in verdict.issues {
            let file = issue.file?.trimmingCharacters(in: .whitespaces)
            let key = (file?.isEmpty ?? true) ? nil : file
            if let index = groups.firstIndex(where: { $0.file == key }) {
                groups[index].issues.append(issue)
            } else {
                groups.append((key, [issue]))
            }
        }
        // Without issues there is nothing concrete to fix: one task with the summary.
        if groups.isEmpty {
            groups = [(nil, [Verdict.Issue(severity: .medium, description: verdict.summary)])]
        }
        // Issues without a file last.
        groups.sort { ($0.file == nil ? 1 : 0) < ($1.file == nil ? 1 : 0) }
        return groups.enumerated().map { index, group in
            let worst = group.issues.map(\.severity).min { rank($0) < rank($1) } ?? .medium
            let title = group.file.map { "Fix \($0)" } ?? "Fix the remaining issues"
            let description = [
                "The final review of the whole request rejected the result: \(verdict.summary)",
                "Fix these issues:",
                group.issues.map { "- [\($0.severity.rawValue)] \($0.description)" + ($0.file.map { " (\($0))" } ?? "") }
                    .joined(separator: "\n"),
            ].joined(separator: "\n")
            return ScoreTask(
                id: "w\(wave)-\(index + 1)", title: title, description: description,
                criteria: group.issues.map(\.description), kind: .code,
                complexity: worst == .high ? 3 : worst == .medium ? 2 : 1,
                files: group.file.map { [$0] } ?? []
            )
        }
    }

    /// Lines of the test output put in the correction task.
    public static let testOutputLines = 40

    /// One task to make the failing tests pass, with the command and the end of its output. Id
    /// `w<wave>-1`, like the review waves.
    public static func testTask(from result: TestGateResult, wave: Int) -> ScoreTask {
        let command = result.command?.display ?? "the tests"
        let output = result.outputTail.suffix(testOutputLines).joined(separator: "\n")
        let description = [
            "The project's tests fail on the integration branch, where every task of the request was merged.",
            "Command: `\(command)` (exit code \(result.exitCode.map(String.init) ?? "unknown")).",
            "Find out why and fix the code so the tests pass. Fix the tests themselves only when they are wrong for the request.",
            "End of the output:",
            "```",
            output.isEmpty ? "(no output)" : output,
            "```",
        ].joined(separator: "\n")
        return ScoreTask(
            id: "w\(wave)-1", title: "Make the tests pass", description: description,
            criteria: [
                "`\(command)` exits with code 0 in the project folder.",
                "No test was deleted, skipped or weakened just to make it pass.",
            ],
            kind: .code, complexity: 2, role: "Testes"
        )
    }

    private static func rank(_ severity: Verdict.Severity) -> Int {
        switch severity {
        case .high: 0
        case .medium: 1
        case .low: 2
        }
    }
}
