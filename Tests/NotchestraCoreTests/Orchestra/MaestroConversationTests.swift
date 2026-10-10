import Foundation
import Testing
@testable import NotchestraCore

/// "Conversar com o maestro": the instructions, how each CLI starts, the score file and the guard.
@Suite struct MaestroConversationTests {
    private func agent(_ id: String, executable: String, interactive: [String]? = nil) -> AgentDefinition {
        AgentDefinition(id: id, name: id, executable: executable, arguments: ["{prompt}"], timeoutSeconds: 10,
                        interactiveArguments: interactive)
    }

    private func conversation(request: String = "Adicionar modo escuro") -> MaestroConversation {
        MaestroConversation(
            orchestraId: "o9",
            config: OrchestraConfig(request: request, workingDirectory: "/tmp/site", maxParallel: 2, maestro: "claude"),
            store: OrchestraStore(root: URL(fileURLWithPath: "/tmp/support/orchestras"))
        )
    }

    private let context = ProjectContext(files: ["README.md", "src/app.ts"], omittedFiles: 0, documents: [])

    @Test func theScoreFileIsInTheOrchestraFolderOutsideTheProject() {
        let chat = conversation()
        #expect(chat.scoreFile.path == "/tmp/support/orchestras/o9/maestro/score.json")
        #expect(chat.maestroFolder.path == "/tmp/support/orchestras/o9/maestro")
    }

    @Test func instructionsTellWhereToWriteThePlanAndToOnlyRead() {
        let text = conversation().instructions(context: context, agents: [agent("kiro", executable: "kiro-cli")])
        #expect(text.contains("/tmp/support/orchestras/o9/maestro/score.json"))
        #expect(text.contains("working in: /tmp/site"))
        #expect(text.contains("You only read the project"))
        #expect(text.contains("Adicionar modo escuro"))
        #expect(text.contains("- src/app.ts"))
        #expect(text.contains("- kiro: kiro"))
        #expect(text.contains("complexity follows this scale"))
        #expect(text.contains(#""tasks": [{"id": "t1""#))
        // A file, not a block in the answer.
        #expect(!text.contains(ScoreParser.openMarker))
        #expect(!conversation(request: "").instructions(context: context, agents: []).contains("The user's request"))
    }

    @Test func claudeGetsASystemPromptTheScoreFolderAndTheRequest() {
        let start = conversation().start(agent: agent("claude", executable: "/opt/homebrew/bin/claude"), instructions: "I")
        #expect(start.arguments == ["--add-dir", "/tmp/support/orchestras/o9/maestro", "--append-system-prompt", "I", "Adicionar modo escuro"])
        #expect(start.typedMessage == nil)
        let empty = conversation(request: "").start(agent: agent("claude", executable: "claude"), instructions: "I")
        #expect(empty.arguments.last == "I")
    }

    @Test func otherMaestrosGetTheInstructionsAsTheFirstMessage() {
        let chat = conversation()
        #expect(chat.start(agent: agent("kiro", executable: "kiro-cli", interactive: ["chat"]), instructions: "I").arguments == ["I"])
        #expect(chat.start(agent: agent("gemini", executable: "agy"), instructions: "I").arguments
            == ["--add-dir", "/tmp/support/orchestras/o9/maestro", "-i", "I"])
        let other = chat.start(agent: agent("x", executable: "/usr/local/bin/aider"), instructions: "I")
        #expect(other.arguments.isEmpty)
        #expect(other.typedMessage == "I")
    }

    @Test func approvingMakesTheOrchestraWithThePlan() {
        let plan = Score(request: "", summary: "Modo escuro em duas tarefas.", tasks: [ScoreTask(id: "t1", title: "A")])
        let config = conversation(request: "").orchestraConfig(plan: plan)
        #expect(config.request == "Modo escuro em duas tarefas.")
        #expect(config.plan == plan)
        #expect(config.maxParallel == 2)
        #expect(config.maestro == "claude")
        #expect(conversation().orchestraConfig(plan: plan).request == "Adicionar modo escuro")
    }

    @Test func prepareWritesTheInstructionsForTheRecord() throws {
        let dir = try TempDir()
        let chat = MaestroConversation(orchestraId: "o1", config: OrchestraConfig(request: "", workingDirectory: "/p"),
                                       store: OrchestraStore(root: dir.url))
        try chat.prepare(instructions: "hello")
        let saved = try String(contentsOf: chat.maestroFolder.appendingPathComponent("conversation-instructions.md"), encoding: .utf8)
        #expect(saved == "hello")
        // A folder with only the conversation is not listed as an orchestra.
        #expect(OrchestraStore(root: dir.url).list().isEmpty)
    }

    @Test func draftCanStartAConversationWithoutARequest() {
        let composer = RunComposer(directory: "/tmp/p", task: "")
        let project = ProjectReadiness(path: NotchestraPaths.resolve("/tmp/p").path, state: .clean, isNotchestraRepository: false)
        let draft = OrchestraDraft()
        #expect(draft.blockers(composer: composer, project: project, maestro: "m", routingError: nil, orchestraInProgress: false) == [.missingRequest])
        #expect(draft.blockers(composer: composer, project: project, maestro: "m", routingError: nil, orchestraInProgress: false, conversation: true).isEmpty)
        let config = draft.makeConfig(composer: composer, project: project, maestro: "m", routingError: nil,
                                      orchestraInProgress: false, conversation: true)
        #expect(config?.request == "")
        #expect(config?.maestro == "m")
    }
}

@Suite struct ScoreFileWatcherTests {
    let dir: TempDir
    let file: URL
    init() throws {
        dir = try TempDir()
        file = dir.url.appendingPathComponent("maestro/score.json")
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
    }

    private func write(_ text: String) throws { try text.write(to: file, atomically: true, encoding: .utf8) }

    static let valid = #"{"summary": "Dois passos.", "tasks": [{"id": "t1", "title": "A"}, {"id": "t2", "title": "B", "dependsOn": ["t1"]}]}"#

    @Test func waitsThenReadsAValidPlanOnceUntilItChanges() throws {
        var watcher = ScoreFileWatcher(file: file, request: "Pedido")
        #expect(watcher.check() == .waiting)
        #expect(watcher.check() == nil)
        try write(Self.valid)
        guard case .ready(let score)? = watcher.check() else { Issue.record("not ready"); return }
        #expect(score.tasks.map(\.id) == ["t1", "t2"])
        #expect(score.request == "Pedido")
        #expect(score.summary == "Dois passos.")
        #expect(watcher.check() == nil)
        try FileManager.default.removeItem(at: file)
        #expect(watcher.check() == .waiting)
    }

    @Test func brokenOrImpossiblePlansAreInvalidAndCanBeWrittenAgain() throws {
        var watcher = ScoreFileWatcher(file: file, request: "")
        try write(#"{"tasks": [{"id": "t1"}]}"#)
        guard case .invalid(let reason)? = watcher.check() else { Issue.record("not invalid"); return }
        #expect(reason.contains("title"))
        try write(#"{"tasks": [{"id": "t1", "title": "A", "dependsOn": ["t1"]}]}"#)
        guard case .invalid(let cycle)? = watcher.check() else { Issue.record("not invalid"); return }
        #expect(cycle.contains("Score is not valid"))
        try write(Self.valid)
        guard case .ready(let score)? = watcher.check() else { Issue.record("not ready"); return }
        // No request: the summary stands for it.
        #expect(score.request == "Dois passos.")
    }

    @Test func acceptsAFenceOrTheBlockOfTheHeadlessAnswer() throws {
        #expect(throws: Never.self) { try ScoreParser.parseFile("```json\n\(Self.valid)\n```", request: "r") }
        let block = "Plano:\n\(ScoreParser.openMarker)\n\(Self.valid)\n\(ScoreParser.closeMarker)"
        #expect(try ScoreParser.parseFile(block, request: "r").tasks.count == 2)
        #expect(throws: ScoreParser.ParseError.noBlock) { try ScoreParser.parseFile("just text", request: "r") }
        var watcher = ScoreFileWatcher(file: file, request: "")
        try write("   \n")
        #expect(watcher.check() == .waiting)
    }

    @Test func theStreamYieldsEachChange() async throws {
        let watcher = ScoreFileWatcher(file: file, request: "r")
        let states = Collector<ScoreFileWatcher.State>()
        let consumer = Task { for await state in watcher.changes(every: .milliseconds(20)) { states.append(state) } }
        defer { consumer.cancel() }
        #expect(try await waitUntil { states.items == [.waiting] })
        try write(Self.valid)
        #expect(try await waitUntil {
            if case .ready? = states.items.last { true } else { false }
        })
        #expect(states.items.count == 2)
    }
}

@Suite struct ReadOnlyGuardTests {
    @Test func changesDuringTheConversationAreUndoneAndTheGuardKeepsWatching() async throws {
        let f = try ReviewLoopFixture()
        try f.shell("echo draft > notes.txt")
        let guardian = ReadOnlyGuard(directory: f.repo.url, runner: TestSupport.runner())
        try await guardian.start()
        try f.shell("echo changed > README.md && echo new > new.txt && echo edited > notes.txt")
        let report = try await guardian.check()
        #expect(!report.isClean)
        #expect(Set(report.changes.map(\.path)) == ["README.md", "new.txt", "notes.txt"])
        #expect(try f.shell("cat README.md") == "hello")
        #expect(try f.shell("cat notes.txt") == "draft")
        #expect(!FileManager.default.fileExists(atPath: f.repo.file("new.txt").path))

        #expect(try await guardian.check().isClean)
        try f.shell("git commit -q --allow-empty -m sneaky")
        let last = try await guardian.finish()
        #expect(last.movedHead)
        #expect(try f.shell("git log --format=%s -1") == "init")
        // Stopped: nothing more is compared.
        try f.shell("echo later > later.txt")
        #expect(try await guardian.finish().isClean)
    }

    @Test func outsideARepositoryThereIsNothingToCompare() async throws {
        let dir = try TempDir()
        let guardian = ReadOnlyGuard(directory: dir.url, runner: TestSupport.runner())
        try await guardian.start()
        #expect(try await guardian.check().isClean)
    }
}

@Suite struct AgentConversationTests {
    private func agent(_ executable: String) -> AgentDefinition {
        AgentDefinition(id: "a", name: "A", executable: executable, arguments: ["{prompt}"], timeoutSeconds: 10)
    }

    @Test func picksTheCLIByItsExecutable() {
        #expect(AgentConversation.of(agent("/opt/homebrew/bin/claude")) == .claude)
        #expect(AgentConversation.of(agent("kiro-cli")) == .kiro)
        #expect(AgentConversation.of(agent("/Users/x/.local/bin/agy")) == .agy)
        #expect(AgentConversation.of(agent("codex")) == .codex)
        #expect(AgentConversation.of(agent("aider")) == .other)
    }

    @Test func whatEachCLIAllows() {
        #expect(AgentConversation.claude.systemPromptFlag == "--append-system-prompt")
        #expect(AgentConversation.kiro.systemPromptFlag == nil)
        #expect(AgentConversation.claude.resumeArguments(conversationId: "s1") == ["--resume", "s1"])
        #expect(AgentConversation.claude.resumeArguments(conversationId: nil) == nil)
        #expect(AgentConversation.agy.resumeArguments(conversationId: "c1") == ["--conversation", "c1"])
        #expect(AgentConversation.kiro.resumeArguments(conversationId: nil) == ["--resume"])
        #expect(AgentConversation.codex.resumeArguments(conversationId: "x") == nil)
        #expect(AgentConversation.other.firstMessageArguments("m") == nil)
        #expect(AgentConversation.agy.firstMessageArguments("m") == ["-i", "m"])
    }

    @Test func readsTheConversationIdOfAHeadlessRun() throws {
        let claude = try String(contentsOf: TestSupport.fixtures.appendingPathComponent("stream-json/claude-review.jsonl"), encoding: .utf8)
        #expect(AgentConversation.claude.conversationId(inRawOutput: claude) == "s1")
        let agy = try String(contentsOf: TestSupport.fixtures.appendingPathComponent("stream-json/agy-review.jsonl"), encoding: .utf8)
        #expect(AgentConversation.agy.conversationId(inRawOutput: agy) == "c1")
        #expect(AgentConversation.claude.conversationId(inRawOutput: "not json\n{\"type\": \"x\"}") == nil)
        #expect(AgentConversation.kiro.conversationId(inRawOutput: claude) == nil)
    }
}

@Suite struct TakeOverStartTests {
    private func agent(_ executable: String, interactive: [String]? = nil) -> AgentDefinition {
        AgentDefinition(id: "a", name: "A", executable: executable, arguments: ["{prompt}"], timeoutSeconds: 10,
                        interactiveArguments: interactive)
    }

    let task = ScoreTask(id: "t3", title: "Testes do tema", description: "Cobrir o toggle.", criteria: ["Passa no CI"])
    let verdict = Verdict(approved: false, summary: "Falta o caso do reload.", issues: [
        Verdict.Issue(severity: .high, description: "Pisca claro no reload", file: "src/theme.ts"),
    ])

    @Test func resumesTheExecutorsConversationWhenTheCLIAllows() {
        let raw = #"{"type":"system","session_id":"abc"}"#
        let claude = TakeOverStart.make(agent: agent("claude"), task: task, directory: "/w/t3", verdict: verdict, executorOutput: raw)
        #expect(claude == InteractiveStart(arguments: ["--resume", "abc"], resumes: true))
        let kiro = TakeOverStart.make(agent: agent("kiro-cli", interactive: ["chat"]), task: task, directory: "/w/t3", verdict: nil, executorOutput: nil)
        #expect(kiro == InteractiveStart(arguments: ["--resume"], resumes: true))
    }

    @Test func otherwiseANewSessionWithTheTaskAndTheLastVerdict() {
        let claude = TakeOverStart.make(agent: agent("claude"), task: task, directory: "/w/t3", verdict: verdict, executorOutput: nil)
        #expect(!claude.resumes)
        let message = try? #require(claude.arguments.first)
        #expect(claude.arguments.count == 1)
        #expect(message?.contains("Task t3: Testes do tema") == true)
        #expect(message?.contains("- Passa no CI") == true)
        #expect(message?.contains("Last review (rejected): Falta o caso do reload.") == true)
        #expect(message?.contains("- [high] Pisca claro no reload (src/theme.ts)") == true)
        #expect(message?.contains("/w/t3") == true)
        let other = TakeOverStart.make(agent: agent("aider"), task: task, directory: "/w/t3", verdict: nil, executorOutput: nil)
        #expect(other.arguments.isEmpty)
        #expect(other.typedMessage?.contains("Task t3") == true)
    }

    @Test func theLaunchAppendsTheStartAndShortensLongArguments() throws {
        let dir = try TempDir()
        let start = InteractiveStart(arguments: ["--append-system-prompt", "You are the maestro of a team of agents\nline 2"])
        let launch = try SessionLaunch.make(
            agent: agent("sh", interactive: ["chat"]), directory: dir.url.path, searchPath: "/bin", start: start, baseEnvironment: [:]
        )
        #expect(launch.arguments == ["chat", "--append-system-prompt", "You are the maestro of a team of agents\nline 2"])
        #expect(launch.commandLine == "sh chat --append-system-prompt \"You are the maestro of a team of age…\"")
    }

    @Test func aTypedFirstMessageIsOnePasteThenReturn() {
        let start = InteractiveStart(typedMessage: "Line one\nLine \u{1B}[201~two")
        #expect(start.typedPayload(bracketedPaste: true) == "\u{1B}[200~Line one\nLine [201~two\u{1B}[201~\r")
        #expect(start.typedPayload(bracketedPaste: false) == "Line one Line [201~two\r")
        #expect(InteractiveStart.plain.typedPayload(bracketedPaste: true) == nil)
    }

    @Test func theLastExecutorOutputOfTheTaskRuns() throws {
        let scratch = try TempDir()
        let store = RunStore(root: scratch.url)
        let config = ReviewLoopConfig(executor: "e", reviewer: "r", workingDirectory: "/w", task: "t")
        var first = RunRecord(runId: "r1", workflow: "review-loop", config: config, startedAt: Date())
        first.rounds = 2
        try store.save(first)
        try store.write("one", runId: "r1", round: 1, file: "executor-raw-output.txt")
        try store.write("two", runId: "r1", round: 2, file: "executor-raw-output.txt")
        var second = RunRecord(runId: "r2", workflow: "review-loop", config: config, startedAt: Date())
        second.rounds = 1
        try store.save(second)
        #expect(store.lastExecutorOutput(runIds: ["r1", "r2"]) == "two")
        try store.write("three", runId: "r2", round: 1, file: "executor-raw-output.txt")
        #expect(store.lastExecutorOutput(runIds: ["r1", "r2"]) == "three")
        #expect(store.lastExecutorOutput(runIds: []) == nil)
    }
}

@Suite struct TakenOverStateTests {
    private func running() -> OrchestraState {
        var state = OrchestraState()
        state.apply(.started(orchestraId: "o", request: "r", directory: "/p"))
        let plan = Score(request: "r", tasks: [
            ScoreTask(id: "t1", title: "A", executor: "kiro", reviewer: "claude"),
            ScoreTask(id: "t2", title: "B", executor: "kiro", reviewer: "claude"),
        ])
        state.apply(.planReady(plan))
        state.apply(.planApproved(plan))
        state.apply(.taskStarted(taskId: "t1", runId: "r1", executor: "kiro", reviewer: "claude", attempt: 1, purpose: .work))
        return state
    }

    @Test func aTakenOverTaskWaitsForTheUserAndComesBackRunning() {
        var state = running()
        #expect(state.canTakeOver("t1"))
        #expect(!state.canTakeOver("t2"))
        state.apply(.taskFinished(taskId: "t1", runId: "r1", outcome: .cancelled, detail: nil))
        state.apply(.taskTakenOver(taskId: "t1", agentId: "kiro", directory: "/w/t1"))
        let task = state.progress(of: "t1")
        #expect(task.status == .takenOver)
        #expect(task.takenOverDirectory == "/w/t1")
        #expect(task.takenOverAgent == "kiro")
        #expect(state.takenOverTasks.map(\.id) == ["t1"])
        #expect(state.runningTasks.isEmpty)
        #expect(!state.canTakeOver("t1"))

        let layout = StageLayout(state: state)
        #expect(layout.tiles.first?.id == "t1")
        #expect(layout.tiles.first?.status == .takenOver)
        #expect(ScoreCard(task: state.orderedTasks[0], progress: task).tone == .takenOver)
        #expect(MaestroSummary(state: state).line.contains("T1 está com você."))

        state.apply(.taskHandedBack(taskId: "t1", choice: .review))
        #expect(state.progress(of: "t1").status == .running)
        #expect(state.progress(of: "t1").takenOverDirectory == nil)
        #expect(state.progress(of: "t1").lastOutcome == nil)
        #expect(StageLayout(state: state).tiles.first { $0.id == "t1" }?.status == .running)
    }

    @Test func aFailedTaskCanBeTakenOverButNotAConflictResolution() {
        var state = running()
        state.apply(.taskFinished(taskId: "t1", runId: "r1", outcome: .maxRoundsReached, detail: "no"))
        #expect(!state.canTakeOver("t1"))
        state.apply(.taskFailed(taskId: "t1", detail: "no"))
        #expect(state.canTakeOver("t1"))
        state.apply(.taskStarted(taskId: "t1", runId: "r2", executor: "fixer", reviewer: "claude", attempt: 1, purpose: .resolveConflict))
        #expect(!state.canTakeOver("t1"))
    }

    @Test func theEndCancelsATakenOverTask() {
        var state = running()
        state.apply(.taskTakenOver(taskId: "t1", agentId: "kiro", directory: "/w/t1"))
        state.apply(.finished(.cancelled, detail: nil))
        #expect(state.progress(of: "t1").status == .cancelled)
        #expect(!state.canTakeOver("t1"))
    }

    @Test func eventsRoundTrip() throws {
        let events: [OrchestraEvent] = [
            .taskTakenOver(taskId: "t1", agentId: "kiro", directory: "/w/t1"),
            .taskHandedBack(taskId: "t1", choice: .discard),
        ]
        let data = try JSONEncoder().encode(events)
        #expect(try JSONDecoder().decode([OrchestraEvent].self, from: data) == events)
    }

    @Test func controlQueuesCommandsUntilTheSchedulerReadsThem() async {
        let control = OrchestraControl()
        await control.takeOver("t1")
        await control.handBack("t1", .done)
        #expect(await control.nextCommand() == .takeOver(taskId: "t1"))
        #expect(await control.nextCommand() == .handBack(taskId: "t1", .done))
        let waiter = Task { await control.nextCommand() }
        try? await Task.sleep(for: .milliseconds(50))
        await control.takeOver("t2")
        #expect(await waiter.value == .takeOver(taskId: "t2"))
        let cancelled = Task { await control.nextCommand() }
        cancelled.cancel()
        #expect(await cancelled.value == nil)
    }
}

@Suite struct ReviewFirstTests {
    @Test func startsWithTheReviewerAgainstTheGivenBase() async throws {
        let f = try ReviewLoopFixture()
        let base = try f.shell("git rev-parse HEAD")
        try f.shell("echo work > work.txt && git add -A && git commit -q -m work")
        let config = ReviewLoopConfig(
            executor: "exec", reviewer: "rev", maxRounds: 3, workingDirectory: f.repo.url.path, task: "Work",
            branch: "main", reviewFirst: true, baseCommit: base
        )
        let events = try await f.run(config, f.catalog(reviewerEnv: ["FAKE_APPROVE_AT": "2"]))
        #expect(events.skeleton == [
            "runStarted(review-loop)", "round 1/3", "start rev reviewer", "finish rev 0", "verdict 1 rejected",
            "round 2/3", "start exec executor", "finish exec 0", "start rev reviewer", "finish rev 0", "verdict 2 approved",
            "finished approved",
        ])
        let record = try f.store.record(runId: "20261007-120000-test")
        #expect(record.baseCommit == base)
        #expect(record.config.reviewFirst)
        #expect(f.store.read(runId: record.runId, round: 1, file: "executor-prompt.md") == nil)
        #expect(f.store.read(runId: record.runId, round: 1, file: "reviewer-prompt.md")?.contains(base) == true)
        // A normal config does not write the new keys.
        let json = String(decoding: try JSONEncoder().encode(f.config()), as: UTF8.self)
        #expect(!json.contains("reviewFirst") && !json.contains("baseCommit"))
    }
}
