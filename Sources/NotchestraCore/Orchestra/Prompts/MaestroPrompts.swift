/// Prompt templates for the maestro (docs/ORQUESTRA.md).
public enum MaestroPrompts {
    /// Asks for a score. `agents` are the ids the maestro may suggest, with name and model.
    public static func plan(
        request: String, workingDirectory: String, context: ProjectContext, agents: [AgentDefinition]
    ) -> String {
        var lines = [
            "You are the maestro of a team of AI coding agents working in: \(workingDirectory)",
            "Split the request below into tasks for other agents. Each task runs in its own git worktree,",
            "is done by one agent and checked by a different reviewer agent. Independent tasks run in parallel.",
            "",
            "Request:",
            request,
            "",
        ]
        lines += projectLines(context: context, agents: agents)
        lines += ["", "Rules:"] + rules + [
            "- Do not modify any files. Only plan.",
            "- Write the summary, titles, descriptions, criteria, role and why in the language of the request. Keep the block keys and the kind values in English.",
            "End your answer with exactly one block in this format:",
            ScoreParser.openMarker,
            scoreExample,
            ScoreParser.closeMarker,
        ]
        return lines.joined(separator: "\n")
    }

    /// The rules of a good plan, shared by the headless plan and the conversation.
    static let rules = [
        "- Each task must be done and reviewed on its own, with concrete acceptance criteria that a reviewer can check.",
        "- Use dependsOn only when a task needs the result of another. Tasks that can run in parallel should not edit the same files.",
        "- Split the request into the fewest tasks that still run well in parallel (1 to 8). Do not add tasks for reviewing or merging; that is automatic.",
        "- Each task is self-contained: an agent can do it reading only its title, description and criteria. List in files the files it will touch.",
        "- Do not make tasks so small that the fixed cost of an agent (reading the project, building, being reviewed) is most of the work. Join them instead.",
        "- kind is one of: code, tests, ui, docs, research, refactor.",
        "- complexity follows this scale. The router gives each task the cheapest agent strong enough for it, so be accurate:",
        "  1 = mechanical and local (a rename, a small fix, text or config in one place).",
        "  2 = logic in a few files.",
        "  3 = design, a decision, or a change spread across the project.",
        "- role is a short label for the task's musician, one or two words (Tests, UI, API, Docs). why is one sentence on why the suggested agent fits the task. Both are optional.",
    ]

    static let scoreExample = #"{"summary": "...", "tasks": [{"id": "t1", "title": "...", "description": "...", "criteria": ["..."], "dependsOn": [], "kind": "code", "complexity": 2, "files": ["optional/path"], "agent": "optional agent id", "role": "optional short label", "why": "optional, one sentence"}]}"#

    /// Project files, guides and agents, as in the headless plan.
    static func projectLines(context: ProjectContext, agents: [AgentDefinition]) -> [String] {
        var lines = ["Project files (git ls-files):"]
        lines += context.files.isEmpty ? ["- (no tracked files)"] : context.files.map { "- \($0)" }
        if context.omittedFiles > 0 { lines.append("- ... and \(context.omittedFiles) more") }
        for document in context.documents {
            lines += ["", "\(document.name) (start):", document.text]
        }
        if !agents.isEmpty {
            lines += ["", "Agents (id: name, model). You may suggest one per task in \"agent\"; the router decides:"]
            lines += agents.map { agent in
                "- \(agent.id): \(agent.name)" + (agent.model.map { ", \($0)" } ?? "")
            }
        }
        return lines
    }

    /// Instructions of the maestro in a conversation with the user ("Conversar com o maestro"): talk,
    /// then write the plan to `scoreFile`, outside the project, as many times as needed.
    public static func conversation(
        request: String, workingDirectory: String, context: ProjectContext, agents: [AgentDefinition], scoreFile: String
    ) -> String {
        var lines = [
            "You are the maestro of a team of AI coding agents working in: \(workingDirectory)",
            "You are talking with the user in a terminal to build a plan together. The plan splits the user's request",
            "into tasks for other agents. Each task runs in its own git worktree, is done by one agent and checked by a",
            "different reviewer agent. Independent tasks run in parallel.",
            "",
            "How this conversation works:",
            "- Read the project as much as you need, ask what is unclear and propose a plan. Adjust it with the user.",
            "- You only read the project. Do not create, edit or delete any file of the project, do not commit and do not run commands that change it. Notchestra undoes any change to the project.",
            "- When the user asks for the plan, or agrees with it, write it to this file, outside the project, replacing what is there:",
            "  \(scoreFile)",
            "- The file holds only the JSON below (no markdown fence). Notchestra reads it at once and shows the plan next to this terminal for the user to approve. If it is not valid, the user will tell you why; fix it and write the file again.",
            "- Writing the file again replaces the plan on the screen. Say in one line that the plan was written.",
            "",
        ]
        if !request.isEmpty {
            lines += ["The user's request, to start with:", request, ""]
        }
        lines += projectLines(context: context, agents: agents)
        lines += ["", "Rules of the plan:"] + rules + [
            "- Write the summary, titles, descriptions, criteria, role and why in the language the user writes in. Keep the keys and the kind values in English.",
            "",
            "Format of the file:",
            scoreExample,
        ]
        return lines.joined(separator: "\n")
    }

    static func planRetry(original: String, error: ScoreParser.ParseError) -> String {
        [
            original,
            "",
            "A previous answer to this request did not end with a valid NOTCHESTRA_SCORE block (\(error.description)).",
            "Answer again and end with exactly one block in the required format.",
        ].joined(separator: "\n")
    }
}

extension MaestroPrompts {
    /// Longest diff put in the prompt; the maestro can read the rest with git.
    public static let maxDiffCharacters = 60_000

    /// Asks the maestro to check the whole result against the request.
    public static func finalReview(
        request: String, workingDirectory: String, baseCommit: String, tasks: [ScoreTask],
        skipped: [String], diff: String, wave: Int, tests: TestGateResult? = nil
    ) -> String {
        var lines = [
            "You are the maestro of a team of AI coding agents. They finished the request below, split into tasks,",
            "and their work was merged into the branch checked out in: \(workingDirectory)",
            "",
            "Request:",
            request,
            "",
            "Tasks done:",
        ]
        lines += tasks.filter { !skipped.contains($0.id) }.map { "- \($0.id): \($0.title)" }
        if !skipped.isEmpty {
            lines += ["Tasks skipped (not done): " + skipped.joined(separator: ", ")]
        }
        if wave > 0 {
            lines += ["This is the review after correction wave \(wave)."]
        }
        if let tests {
            lines += ["", "Test gate on this branch: \(tests.description)"]
            if tests.status == .failed || tests.status == .couldNotRun, !tests.outputTail.isEmpty {
                lines += ["End of the test output:", "```"] + tests.outputTail.suffix(20) + ["```"]
            }
        }
        let shown = diff.count > maxDiffCharacters ? String(diff.prefix(maxDiffCharacters)) : diff
        lines += [
            "",
            "Review the whole result against the request. The changes are `git diff \(baseCommit) HEAD`.",
            diff.count > maxDiffCharacters
                ? "The diff below is cut at \(maxDiffCharacters) characters; read the rest with git."
                : "The full diff is below.",
            "Run the checks you need (build, tests). Do not modify any files.",
            "```diff",
            shown.isEmpty ? "(no changes)" : shown,
            "```",
            "Reject only for problems that matter for the request: missing parts, bugs, parts that do not work together.",
            "Each issue becomes a correction task for another agent, so make each one concrete and name the file.",
            "End your answer with exactly one block in this format:",
            VerdictParser.openMarker,
            #"{"approved": true|false, "summary": "...", "issues": [{"severity": "high|medium|low", "description": "...", "file": "optional"}]}"#,
            VerdictParser.closeMarker,
            ReviewLoopPrompts.verdictLanguage,
        ]
        return lines.joined(separator: "\n")
    }
}
