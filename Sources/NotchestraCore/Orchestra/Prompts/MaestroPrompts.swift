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
            "Project files (git ls-files):",
        ]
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
        lines += [
            "",
            "Rules:",
            "- Each task must be done and reviewed on its own, with concrete acceptance criteria that a reviewer can check.",
            "- Use dependsOn only when a task needs the result of another. Tasks that can run in parallel should not edit the same files.",
            "- kind is one of: code, tests, ui, docs, research, refactor. complexity is 1 (small), 2 (medium) or 3 (hard).",
            "- Prefer few, meaningful tasks (1 to 8). Do not add tasks for reviewing or merging; that is automatic.",
            "- Do not modify any files. Only plan.",
            "End your answer with exactly one block in this format:",
            ScoreParser.openMarker,
            #"{"summary": "...", "tasks": [{"id": "t1", "title": "...", "description": "...", "criteria": ["..."], "dependsOn": [], "kind": "code", "complexity": 2, "files": ["optional/path"], "agent": "optional agent id"}]}"#,
            ScoreParser.closeMarker,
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
