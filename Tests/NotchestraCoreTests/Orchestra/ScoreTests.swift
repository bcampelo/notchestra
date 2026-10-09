import Foundation
import Testing
@testable import NotchestraCore

@Suite struct ScoreTests {
    private func task(_ id: String, _ deps: [String] = [], complexity: Int = 2, title: String? = nil) -> ScoreTask {
        ScoreTask(id: id, title: title ?? "Task \(id)", dependsOn: deps, complexity: complexity)
    }

    @Test func validScoreHasNoProblemsAndDepths() {
        let score = Score(request: "r", tasks: [task("a"), task("b"), task("c", ["a", "b"]), task("d", ["c"])])
        #expect(score.problems.isEmpty)
        #expect(score.depths == ["a": 0, "b": 0, "c": 1, "d": 2])
        #expect(score.topologicalOrder == ["a", "b", "c", "d"])
    }

    @Test func topologicalOrderPutsDependenciesFirstEvenWhenListedLater() {
        let score = Score(request: "r", tasks: [task("c", ["b"]), task("a"), task("b", ["a"])])
        #expect(score.topologicalOrder == ["a", "b", "c"])
    }

    @Test func reportsDuplicatesEmptyFieldsAndComplexity() {
        let score = Score(request: "r", tasks: [
            task("a"), task("a"), task("a"), task(" "), task("b", title: ""), task("c", complexity: 4),
        ])
        #expect(score.problems == [
            .duplicatedId("a"), .emptyId(position: 4), .emptyTitle(id: "b"), .invalidComplexity(id: "c", value: 4),
        ])
    }

    @Test func reportsUnknownAndSelfDependencies() {
        let score = Score(request: "r", tasks: [task("a", ["a"]), task("b", ["zz"])])
        #expect(score.problems == [.dependsOnItself(id: "a"), .unknownDependency(id: "b", dependency: "zz")])
    }

    @Test func detectsCycles() {
        let score = Score(request: "r", tasks: [task("a", ["c"]), task("b", ["a"]), task("c", ["b"]), task("d")])
        #expect(score.problems == [.cycle(["a", "c", "b", "a"])])
        #expect(score.topologicalOrder == nil)
        #expect(score.depths == ["d": 0])
        #expect(Score(request: "r", tasks: []).problems == [.noTasks])
    }

    @Test func taskPromptJoinsTitleDescriptionAndFiles() {
        let t = ScoreTask(id: "t1", title: "Add login", description: "Use the form.\n", files: ["a.swift", "b.swift"])
        #expect(t.prompt == "Add login\n\nUse the form.\n\nFiles you will probably touch: a.swift, b.swift")
        #expect(ScoreTask(id: "t1", title: "Only title").prompt == "Only title")
    }
}

@Suite struct ScoreParserTests {
    @Test func parsesTheLastBlockWithDefaults() throws {
        let text = """
        draft
        <<<NOTCHESTRA_SCORE
        {"tasks": [{"id": "x", "title": "old"}]}
        NOTCHESTRA_SCORE>>>
        final
        <<<NOTCHESTRA_SCORE
        {"summary": "Plan.", "tasks": [
          {"id": "t1", "title": "One", "kind": "tests", "complexity": 3, "agent": "claude-opus"},
          {"id": "t2", "title": "Two", "dependsOn": ["t1"], "criteria": ["c"], "files": ["f"]}
        ]}
        NOTCHESTRA_SCORE>>>
        """
        let score = try ScoreParser.parse(text, request: "Do it")
        #expect(score.request == "Do it")
        #expect(score.summary == "Plan.")
        #expect(score.tasks.map(\.id) == ["t1", "t2"])
        #expect(score.tasks[0].kind == .tests)
        #expect(score.tasks[0].complexity == 3)
        #expect(score.tasks[0].suggestedAgent == "claude-opus")
        #expect(score.tasks[1].kind == .code)
        #expect(score.tasks[1].complexity == 2)
        #expect(score.tasks[1].description == "")
        #expect(score.tasks[1].criteria == ["c"])
        #expect(score.tasks[1].executor == nil)
    }

    @Test func reportsMissingBlockBrokenJSONAndInvalidPlans() {
        #expect(throws: ScoreParser.ParseError.noBlock) { try ScoreParser.parse("no block", request: "r") }
        do {
            _ = try ScoreParser.parse("<<<NOTCHESTRA_SCORE\n{\"tasks\": [{\"id\": \"t1\"}]}\nNOTCHESTRA_SCORE>>>", request: "r")
            Issue.record("expected an error")
        } catch {
            #expect(error.description.contains("missing key 'title' in tasks[0]"))
        }
        #expect(throws: ScoreParser.ParseError.self) {
            try ScoreParser.parse("<<<NOTCHESTRA_SCORE\n{\"tasks\": [{\"id\": \"t1\", \"title\": \"a\", \"kind\": \"magic\"}]}\nNOTCHESTRA_SCORE>>>", request: "r")
        }
        let cyclic = "<<<NOTCHESTRA_SCORE\n{\"tasks\": [{\"id\": \"a\", \"title\": \"a\", \"dependsOn\": [\"a\"]}]}\nNOTCHESTRA_SCORE>>>"
        #expect(throws: ScoreParser.ParseError.invalidScore([.dependsOnItself(id: "a")])) {
            try ScoreParser.parse(cyclic, request: "r")
        }
    }

    @Test func roleAndWhyAreOptionalAndTrimmed() throws {
        let text = """
        <<<NOTCHESTRA_SCORE
        {"tasks": [
          {"id": "t1", "title": "One", "role": " Testes ", "agent": "claude-sonnet", "why": "  Sonnet escreve\\n testes rápido. "},
          {"id": "t2", "title": "Two", "role": "  ", "why": ""},
          {"id": "t3", "title": "Three"}
        ]}
        NOTCHESTRA_SCORE>>>
        """
        let score = try ScoreParser.parse(text, request: "r")
        #expect(score.tasks[0].role == "Testes")
        #expect(score.tasks[0].why == "Sonnet escreve testes rápido.")
        #expect(score.tasks[0].label == "T1 · TESTES")
        #expect(score.tasks[1].role == nil, "blank counts as missing")
        #expect(score.tasks[1].why == nil)
        #expect(score.tasks[2].label == "T3")
        // Kept on disk with the rest of the plan; missing ones stay out of the JSON.
        let data = try JSONEncoder().encode(score)
        #expect(try JSONDecoder().decode(Score.self, from: data) == score)
        let json = String(decoding: try JSONEncoder().encode(score.tasks[2]), as: UTF8.self)
        #expect(!json.contains("role") && !json.contains("why"))
    }

    @Test func maestroPromptAsksForRoleAndWhy() {
        let prompt = MaestroPrompts.plan(request: "r", workingDirectory: "/p", context: ProjectContext(files: [], omittedFiles: 0, documents: []), agents: [])
        #expect(prompt.contains(#""role": "optional short label""#))
        #expect(prompt.contains(#""why": "optional, one sentence""#))
        #expect(prompt.contains("role and why in the language of the request"))
    }

    @Test func scoreRoundTripsWithRouterFields() throws {
        var score = Score(request: "r", summary: "s", tasks: [ScoreTask(id: "t1", title: "a", suggestedAgent: "kiro")])
        score.tasks[0].executor = "kiro"
        score.tasks[0].reviewer = "claude"
        score.tasks[0].routing = RoutingReason(executorSource: .user, skipped: [.init(agentId: "x", reason: .overQuota(percent: 90, window: .week))])
        let data = try JSONEncoder().encode(score)
        #expect(try JSONDecoder().decode(Score.self, from: data) == score)
    }
}

@Suite struct MaestroTests {
    let fixture: ReviewLoopFixture
    init() throws { fixture = try ReviewLoopFixture() }

    private func planner(_ env: [String: String] = [:], timeout: Int = 10) -> AgentDefinition {
        TestSupport.agent(id: "maestro", script: "fake-planner.sh", timeout: timeout,
                          env: ["FAKE_STATE_FILE": fixture.scratch.file("planner-state").path].merging(env) { $1 })
    }

    private var calls: Int {
        (try? String(contentsOf: fixture.scratch.file("planner-state"), encoding: .utf8))
            .flatMap { Int($0.trimmingCharacters(in: .whitespacesAndNewlines)) } ?? 0
    }

    private func plan(_ agent: AgentDefinition, agents: [AgentDefinition] = []) async throws -> Maestro.Result {
        let context = try await ProjectContext.gather(directory: fixture.repo.url, runner: TestSupport.runner())
        return try await Maestro(agent: agent, runner: TestSupport.runner())
            .plan(request: "Make files", directory: fixture.repo.url, context: context, agents: agents)
    }

    @Test func plansWithTheFakePlannerAndSendsTheContext() async throws {
        try fixture.shell("printf '# Guide\\nUse tabs.' > AGENTS.md && mkdir -p src && touch src/x.swift && git add -A && git commit -qm docs")
        let promptFile = fixture.scratch.file("prompt.txt")
        let lines = Collector<AgentOutputLine>()
        let context = try await ProjectContext.gather(directory: fixture.repo.url, runner: TestSupport.runner())
        #expect(context.files == ["AGENTS.md", "README.md", "src/x.swift"])
        #expect(context.documents.map(\.name) == ["README.md", "AGENTS.md"])
        let agents = [AgentDefinition(id: "claude-opus", name: "Claude · Opus", executable: "claude",
                                      arguments: ["{prompt}"], timeoutSeconds: 1, model: "opus")]
        let result = try await Maestro(agent: planner(["FAKE_PROMPT_FILE": promptFile.path]), runner: TestSupport.runner())
            .plan(request: "Make files", directory: fixture.repo.url, context: context, agents: agents) { lines.append($0) }
        guard case .score(let score) = result.outcome else { Issue.record("\(result.outcome)"); return }
        #expect(score.tasks.map(\.id) == ["t1", "t2", "t3"])
        #expect(score.request == "Make files")
        #expect(result.attempts.count == 1)
        let prompt = try String(contentsOf: promptFile, encoding: .utf8)
        #expect(prompt.contains("Make files"))
        #expect(prompt.contains("- src/x.swift"))
        #expect(prompt.contains("AGENTS.md (start):\n# Guide\nUse tabs."))
        #expect(prompt.contains("- claude-opus: Claude · Opus, opus"))
        #expect(prompt.contains(ScoreParser.openMarker))
        #expect(lines.items.contains(AgentOutputLine(stream: .stderr, text: "fake-planner: planning")))
    }

    @Test func retriesOnceWhenTheBlockIsMissing() async throws {
        let result = try await plan(planner(["FAKE_BROKEN_CALLS": "1"]))
        guard case .score = result.outcome else { Issue.record("\(result.outcome)"); return }
        #expect(calls == 2)
        #expect(result.attempts[1].prompt.contains("did not end with a valid NOTCHESTRA_SCORE block (No NOTCHESTRA_SCORE block found.)"))
    }

    @Test func invalidPlanIsRetriedAndThenGivesUp() async throws {
        let cyclic = #"{"tasks": [{"id": "a", "title": "A", "dependsOn": ["b"]}, {"id": "b", "title": "B", "dependsOn": ["a"]}]}"#
        let result = try await plan(planner(["FAKE_SCORE": cyclic]))
        guard case .invalid(let detail) = result.outcome else { Issue.record("\(result.outcome)"); return }
        #expect(calls == 2)
        #expect(detail.contains("Dependency cycle: a -> b -> a."))
        #expect(result.attempts[1].prompt.contains("Dependency cycle"))
    }

    @Test func failingOrMissingPlannerFails() async throws {
        let failing = try await plan(planner(["FAKE_EXIT_CODE": "2"]))
        guard case .failed(let detail) = failing.outcome else { Issue.record("\(failing.outcome)"); return }
        #expect(detail.hasPrefix("Maestro 'maestro' exited with code 2"))

        let missing = AgentDefinition(id: "ghost", name: "g", executable: "notchestra-no-such-cli", arguments: ["{prompt}"], timeoutSeconds: 5)
        let result = try await plan(missing)
        #expect(result.outcome == .failed("Maestro 'ghost' could not start: 'notchestra-no-such-cli' not found in PATH."))
    }

    @Test func plannerThatChangesFilesFailsAndIsUndone() async throws {
        let result = try await plan(planner(["FAKE_SIDE_EFFECT": "echo x > notes.txt"]))
        guard case .failed(let detail) = result.outcome else { Issue.record("\(result.outcome)"); return }
        #expect(detail.contains("notes.txt (created)"))
        #expect(!FileManager.default.fileExists(atPath: fixture.repo.file("notes.txt").path))
    }
}
