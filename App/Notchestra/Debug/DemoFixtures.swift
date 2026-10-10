#if DEBUG
import Foundation
import NotchestraCore

/// Debug only: a fake run history written to a temporary `RunStore`, with transcripts, prompts,
/// verdicts and warnings. Used by the window snapshots; no agent is called.
@MainActor
enum DemoFixtures {
    static let agentNames = ["kiro": "Kiro", "claude": "Claude Code", "codex": "ChatGPT (Codex)"]
    static let home = "/Users/breno/Projetos"
    static let liveRunId = "20261007-201500-live"

    struct Fixture {
        let root: URL
        let store: RunStore
    }

    /// Writes the demo history under a new temporary folder.
    /// - Parameter manyProjects: adds runs in 9 more projects (12 in all) and orchestra task runs, for
    ///   the sidebar with a long "Recentes".
    static func make(now: Date = Date(), manyProjects: Bool = false) -> Fixture {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("notchestra-demo-\(UUID().uuidString)", isDirectory: true)
        let store = RunStore(root: root.appendingPathComponent("runs", isDirectory: true))
        for run in pastRuns(now: now) { write(run, to: store) }
        if manyProjects { for run in moreProjectRuns(now: now) { write(run, to: store) } }
        write(liveRun(now: now, upToEvent: nil), to: store)
        return Fixture(root: root, store: store)
    }

    /// Plays the live demo run into a view model (same events as on disk).
    /// - Parameter reviewing: the executor finished round 2 and the reviewer (Claude) prints now, a few
    ///   lines a second, so the agent cards show the reviewer playing with its meter up (`Janela.dc.html`).
    static func playLive(on viewModel: RunViewModel, now: Date = Date(), reviewing: Bool = false) {
        let run = liveRun(now: now, upToEvent: nil)
        viewModel.setAgentNames(agentNames)
        viewModel.begin(at: run.record.startedAt)
        for (offset, event) in run.events {
            viewModel.apply(event, at: run.record.startedAt.addingTimeInterval(offset))
        }
        viewModel.setRecord(run.record)
        guard reviewing else { return }
        viewModel.apply(.agentFinished(agentId: "kiro", exitCode: 0, duration: .seconds(161)), at: now.addingTimeInterval(-92))
        viewModel.apply(.agentStarted(agentId: "claude", role: .reviewer), at: now.addingTimeInterval(-91))
        let lines: [(String, AgentDisplayLine.Kind)] = [
            ("Lendo a diferença desde 0230723", .text),
            ("$ git diff --stat 0230723..HEAD", .command),
            ("• Read src/signup/validate.ts", .tool),
            ("• Read src/signup/Form.tsx", .tool),
            ("A rodada 1 apontou espaços no e-mail. Conferindo a correção.", .text),
            ("$ npm test -- validate", .command),
            ("✓ 4 testes passaram", .text),
            ("• Read src/signup/validate.test.ts", .tool),
            ("$ npm run lint", .command),
            ("✗ comando negado: npm run lint", .error),
            ("Conferindo o limite de 8 caracteres da senha", .text),
            ("$ npm test -- --coverage", .command),
        ]
        for (index, line) in lines.enumerated() {
            // The first half spread over the last minute and a half, the rest in the last two seconds.
            let ago = index < 6 ? 90 - Double(index) * 15 : 1.9 - Double(index - 6) * 0.3
            viewModel.apply(.agentOutput(agentId: "claude", line: line.0, stream: .stdout, kind: line.1), at: now.addingTimeInterval(-ago))
        }
    }

    // MARK: Runs

    struct DemoRun {
        var record: RunRecord
        var events: [(TimeInterval, RunEvent)]
        var files: [(round: Int, name: String, contents: String)]
    }

    static func config(
        project: String, task: String, criteria: [String], executor: String = "kiro", reviewer: String = "claude",
        maxRounds: Int = 5
    ) -> ReviewLoopConfig {
        ReviewLoopConfig(
            executor: executor, reviewer: reviewer, maxRounds: maxRounds,
            workingDirectory: "\(home)/\(project)", task: task, acceptanceCriteria: criteria
        )
    }

    private static let fizzTask = """
    Create fizzbuzz.py that prints FizzBuzz from 1 to 30, and test_fizzbuzz.py with unittest tests.
    Keep the logic in a function so it can be tested without capturing stdout.
    """

    static func liveRun(now: Date, upToEvent: Int?) -> DemoRun {
        let config = config(
            project: "notchestra-teste",
            task: "Add input validation to the signup form and show inline errors under each field",
            criteria: ["Empty e-mail shows an error", "Password needs 8 characters", "Tests cover both cases"]
        )
        var builder = Builder(config: config, runId: liveRunId, start: now.addingTimeInterval(-4 * 60 - 12))
        builder.round(1, executorLines: executorLines(files: ["src/signup/validate.ts", "src/signup/Form.tsx"]),
                      reviewerLines: reviewerLines(approved: false),
                      verdict: Verdict(approved: false, summary: "Password rule is right, but the e-mail error never shows when the field is only spaces.", issues: [
                          .init(severity: .high, description: "Whitespace-only e-mail passes validation", file: "src/signup/validate.ts"),
                          .init(severity: .medium, description: "No test for the password boundary (7 vs 8 characters)", file: "src/signup/validate.test.ts"),
                          .init(severity: .low, description: "Error text is not announced to VoiceOver (missing aria-live)", file: "src/signup/Form.tsx"),
                      ]))
        builder.startRound(2)
        builder.startAgent("kiro", .executor, lines: [
            "Reading the reviewer feedback for round 1",
            "[tool] Reading src/signup/validate.ts",
            "[tool] Editing src/signup/validate.ts: trim the e-mail before checking",
            "warning: npm WARN deprecated inflight@1.0.6", "!stderr",
            "[tool] Editing src/signup/validate.test.ts: add boundary tests for 7 and 8 characters",
            "[tool] Running: npm test -- validate",
            " PASS  src/signup/validate.test.ts",
            "  ✓ rejects an empty e-mail (3 ms)",
            "  ✓ rejects an e-mail with only spaces (1 ms)",
            "  ✓ rejects a 7 character password",
            "  ✓ accepts an 8 character password",
        ])
        var run = builder.build(finished: nil)
        if let upToEvent { run.events = Array(run.events.prefix(upToEvent)) }
        return run
    }

    // MARK: Stream-json

    /// A run whose reviewer (Claude) printed stream-json: the reviewer tab shows the formatted lines,
    /// made by the real `StreamJSONParser` from these events. Only in the Fase 4 snapshots.
    static let streamRunId = "20261008-154500-strm"

    static func writeStreamRun(to store: RunStore, now: Date = Date()) {
        write(streamRun(now: now), to: store)
    }

    /// Fase 4.1, step 8: the executor hits a service error and runs again; the reviewer rebuilds and
    /// rewrites Package.resolved, which is put back without failing the review.
    static let robustRunId = "20261009-221500-rbst"

    static func writeRobustRun(to store: RunStore, now: Date = Date()) {
        write(robustRun(now: now), to: store)
    }

    static func robustRun(now: Date) -> DemoRun {
        let config = config(
            project: "notchestra-teste",
            task: "Cache the parsed config so the second load does not read the disk again",
            criteria: ["Second load does not read the file", "Tests cover the cache"],
            maxRounds: 3
        )
        var b = Builder(config: config, runId: robustRunId, start: now.addingTimeInterval(-12 * 60))
        b.startRound(1)
        b.startAgent("kiro", .executor, lines: ["Reading Sources/Config/Loader.swift.", "error: dispatch failure", "!stderr"])
        b.finishAgent("kiro", exitCode: 1)
        b.emit(.warning(.agentRetried(agentId: "kiro", role: .executor, round: 1, attempt: 2, reason: "error: dispatch failure")), after: 0.2)
        b.startAgent("kiro", .executor, lines: executorLines(files: ["Sources/Config/Loader.swift", "Tests/LoaderTests.swift"]))
        b.finishAgent("kiro", exitCode: 0)
        b.startAgent("claude", .reviewer, lines: ["$ swift build", "$ swift test", "Both criteria are met."])
        b.emit(.warning(.reviewerChangedIgnoredFiles(agentId: "claude", round: 1, changes: [
            WorkspaceChange(path: "Package.resolved", kind: .modified),
        ])), after: 0.5)
        b.finishAgent("claude", exitCode: 0)
        let approved = Verdict(approved: true, summary: "The cache is used on the second load and the tests cover it.", issues: [])
        b.emit(.verdict(round: 1, approved), after: 0.1)
        return b.build(finished: .approved, detail: "Approved in round 1: \(approved.summary)")
    }

    static func streamRun(now: Date) -> DemoRun {
        let project = "\(home)/notchestra-teste"
        let config = config(
            project: "notchestra-teste",
            task: "Add input validation to the signup form and show inline errors under each field",
            criteria: ["Empty e-mail shows an error", "Password needs 8 characters", "Tests cover both cases"],
            maxRounds: 3
        )
        var b = Builder(config: config, runId: streamRunId, start: now.addingTimeInterval(-50 * 60))
        b.startRound(1)
        b.startAgent("kiro", .executor, lines: executorLines(files: ["src/signup/validate.ts", "src/signup/Form.tsx"]))
        b.finishAgent("kiro", exitCode: 0)
        let rejected = Verdict(approved: false, summary: "An e-mail with only spaces still passes: the trim runs after the check.", issues: [
            .init(severity: .high, description: "Whitespace-only e-mail passes validation", file: "src/signup/validate.ts"),
        ])
        b.startAgent("claude", .reviewer, display: StreamJSONParser.lines(in: reviewerStream(project: project, verdict: rejected), workingDirectory: project))
        b.finishAgent("claude", exitCode: 0)
        b.emit(.verdict(round: 1, rejected), after: 0.1)
        b.setVerdict(rejected)
        b.startRound(2)
        b.startAgent("kiro", .executor, lines: executorLines(files: ["src/signup/validate.ts"]))
        b.finishAgent("kiro", exitCode: 0)
        let approved = Verdict(approved: true, summary: "Whitespace is trimmed before the check and both cases have tests.", issues: [])
        b.startAgent("claude", .reviewer, display: StreamJSONParser.lines(in: reviewerStream(project: project, verdict: approved), workingDirectory: project))
        b.finishAgent("claude", exitCode: 0)
        b.emit(.verdict(round: 2, approved), after: 0.1)
        return b.build(finished: .approved, detail: "Approved in round 2: \(approved.summary)")
    }

    /// Events as `claude -p --output-format stream-json --verbose` prints them (shape checked with a
    /// real call), for a review that ends with `verdict`.
    private static func reviewerStream(project: String, verdict: Verdict) -> String {
        func json(_ object: Any) -> String {
            String(decoding: (try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys, .withoutEscapingSlashes])) ?? Data(), as: UTF8.self)
        }
        func assistant(_ blocks: [[String: Any]]) -> String {
            json(["type": "assistant", "message": ["role": "assistant", "content": blocks]])
        }
        func text(_ text: String) -> String { assistant([["type": "text", "text": text]]) }
        func tool(_ name: String, _ input: [String: Any]) -> String {
            assistant([["type": "tool_use", "id": "tu", "name": name, "input": input]])
        }
        func result(_ content: String, error: Bool) -> String {
            json(["type": "user", "message": ["role": "user", "content": [["type": "tool_result", "tool_use_id": "tu", "content": content, "is_error": error]]]])
        }
        let verdictJSON = json(["approved": verdict.approved, "summary": verdict.summary, "issues": verdict.issues.map {
            ["severity": $0.severity.rawValue, "description": $0.description, "file": $0.file ?? ""]
        }])
        let answer = (verdict.approved
            ? "Every acceptance criterion is met."
            : "The password rule is right, but one criterion is not met yet.")
            + "\n\n<<<NOTCHESTRA_VERDICT\n\(verdictJSON)\nNOTCHESTRA_VERDICT>>>"
        var events = [
            json(["type": "system", "subtype": "init", "cwd": project, "tools": ["Bash", "Read", "Grep", "Glob"]]),
            text("I'll review the changes since the base commit."),
            tool("Bash", ["command": "git diff --stat 0230723..HEAD", "description": "Changed files"]),
            result(" src/signup/validate.ts | 34 +++++++++--\n src/signup/Form.tsx | 21 +++++--", error: false),
            tool("Read", ["file_path": "\(project)/src/signup/validate.ts"]),
            tool("Grep", ["pattern": "isValidEmail", "path": project]),
            tool("Bash", ["command": "npm test -- validate", "description": "Run the tests"]),
        ]
        if verdict.approved {
            events += [
                result("PASS src/signup/validate.test.ts\nTests: 6 passed", error: false),
                text("All 6 tests pass, including 7 and 8 character passwords."),
            ]
        } else {
            events += [
                result("FAIL src/signup/validate.test.ts\n  ● rejects an e-mail with only spaces", error: true),
                text("The whitespace case fails: `trim()` runs after `isValidEmail`."),
                tool("Bash", ["command": "git diff 0230723..HEAD -- src/signup/validate.ts", "description": "Look at the check"]),
            ]
        }
        events += [
            text(answer),
            json(["type": "result", "subtype": "success", "is_error": false, "result": answer, "permission_denials": []]),
        ]
        return events.joined(separator: "\n")
    }

    /// One approved run in each of 8 more projects, plus three task runs of the orchestra on
    /// `loja-online`, which work in worktrees but count in the project.
    static func moreProjectRuns(now: Date) -> [DemoRun] {
        let projects: [(String, String)] = [
            ("app-financas", "Export the monthly report as CSV"),
            ("blog-tecnico", "Add reading time to each post"),
            ("cli-backup", "Skip files listed in .backupignore"),
            ("dotfiles", "Install script for a new Mac"),
            ("portfolio", "Lazy load the project images"),
            ("chatbot-suporte", "Answer with the order status"),
            ("painel-admin", "Filter users by sign-up date"),
            ("scraper-precos", "Retry requests that time out"),
        ]
        var runs = projects.enumerated().map { index, item in
            let start = now.addingTimeInterval(-Double(index + 1) * 26 * 3600)
            var b = Builder(
                config: config(project: item.0, task: item.1, criteria: ["Tests pass"], maxRounds: 3),
                runId: String(format: "20261001-%02d0000-more", index), start: start
            )
            b.round(1, executorLines: executorLines(files: ["main.py"]), reviewerLines: reviewerLines(approved: true),
                    verdict: Verdict(approved: true, summary: "Done.", issues: []))
            return b.build(finished: .approved)
        }
        let tasks = [("t1", "Modelo do carrinho e do cupom"), ("t2", "API do carrinho"), ("t3", "Tela do carrinho")]
        for (index, task) in tasks.enumerated() {
            let worktree = "/Users/breno/Library/Application Support/Notchestra/worktrees/\(DemoOrchestra.runningId)/\(task.0)"
            let config = ReviewLoopConfig(
                executor: "kiro", reviewer: "claude", maxRounds: 3, workingDirectory: worktree, task: task.1,
                branch: "notchestra/orq-\(DemoOrchestra.runningId)-\(task.0)"
            )
            var b = Builder(config: config, runId: "20261008-15\(index + 1)000-orqt", start: now.addingTimeInterval(-Double(3 - index) * 600))
            b.round(1, executorLines: executorLines(files: ["cart.py"]), reviewerLines: reviewerLines(approved: true),
                    verdict: Verdict(approved: true, summary: "Done.", issues: []))
            var run = b.build(finished: .approved)
            run.record.branch = config.branch
            run.record.orchestra = RunOrigin(orchestraId: DemoOrchestra.runningId, taskId: task.0, projectPath: DemoOrchestra.directory)
            runs.append(run)
        }
        return runs
    }

    static func pastRuns(now: Date) -> [DemoRun] {
        var runs: [DemoRun] = []

        // Approved in round 2, with refused tool calls in round 2.
        var a = Builder(
            config: config(project: "notchestra-teste", task: fizzTask, criteria: [
                "fizzbuzz.py exists and handles multiples of 3, 5 and 15",
                "test_fizzbuzz.py covers the three cases",
            ], maxRounds: 3),
            runId: "20261007-180033-1109", start: now.addingTimeInterval(-2 * 3600)
        )
        a.round(1, executorLines: executorLines(files: ["fizzbuzz.py", "test_fizzbuzz.py"]), reviewerLines: reviewerLines(approved: false),
                verdict: Verdict(approved: false, summary: "Multiples of 15 print Fizz instead of FizzBuzz.", issues: [
                    .init(severity: .high, description: "15 prints Fizz: the % 3 check runs before % 15", file: "fizzbuzz.py"),
                ]))
        a.round(2, executorLines: executorLines(files: ["fizzbuzz.py"]), reviewerLines: reviewerLines(approved: true),
                verdict: Verdict(approved: true, summary: "fizzbuzz.py maps 15/3/5 correctly and all 4 tests pass.", issues: []),
                reviewerWarning: [
                    PermissionDenial(tool: "Bash", detail: "python3 fizzbuzz.py"),
                    PermissionDenial(tool: "Bash", detail: "PYTHONDONTWRITEBYTECODE=1 python3 -m unittest -v test_fizzbuzz"),
                ])
        runs.append(a.build(finished: .approved, detail: "Approved in round 2: fizzbuzz.py maps 15/3/5 correctly and all 4 tests pass."))

        // Max rounds without approval.
        var b = Builder(
            config: config(project: "notchestra-teste", task: "Refactor the CSV importer to stream rows instead of loading the whole file", criteria: [
                "Memory stays flat for a 1 GB file", "Existing tests pass",
            ], maxRounds: 3),
            runId: "20261006-150210-8c1e", start: now.addingTimeInterval(-26 * 3600)
        )
        for round in 1...3 {
            b.round(round, executorLines: executorLines(files: ["importer/csv.py"]), reviewerLines: reviewerLines(approved: false),
                    verdict: Verdict(approved: false, summary: "Rows are streamed, but the header is parsed again for every chunk.", issues: [
                        .init(severity: .medium, description: "Header parsed per chunk", file: "importer/csv.py"),
                    ]))
        }
        runs.append(b.build(finished: .maxRoundsReached, detail: "Not approved after 3 rounds. Last summary: Rows are streamed, but the header is parsed again for every chunk."))

        // Reviewer failed: expired session.
        var c = Builder(
            config: config(project: "site-pessoal", task: "Add a dark mode toggle to the header that remembers the choice", criteria: [
                "Follows the system setting by default", "Choice survives a reload",
            ]),
            runId: "20261005-093011-a3f0", start: now.addingTimeInterval(-3 * 86400)
        )
        c.startRound(1)
        c.startAgent("kiro", .executor, lines: executorLines(files: ["src/components/Header.astro", "src/scripts/theme.ts"]))
        c.finishAgent("kiro", exitCode: 0)
        c.startAgent("claude", .reviewer, lines: ["Failed to authenticate. API Error: 401 {\"type\":\"error\",\"error\":{\"type\":\"authentication_error\",\"message\":\"OAuth token has expired.\"}}"])
        c.finishAgent("claude", exitCode: 1)
        runs.append(c.build(finished: .reviewerFailed, detail: "Reviewer 'claude' exited with code 1 in round 1: Failed to authenticate. API Error: 401 OAuth token has expired."))

        // Cancelled during the executor.
        var d = Builder(
            config: config(project: "site-pessoal", task: "Generate Open Graph images for every blog post at build time", criteria: []),
            runId: "20261004-201544-77d2", start: now.addingTimeInterval(-4 * 86400)
        )
        d.startRound(1)
        d.startAgent("kiro", .executor, lines: ["[tool] Reading astro.config.mjs", "[tool] Installing satori"])
        runs.append(d.build(finished: .cancelled, detail: "Run was cancelled."))

        // Approved without any change in the round.
        var e = Builder(
            config: config(project: "api-pagamentos", task: "Make sure refunds above the original amount are rejected", criteria: [
                "Returns 422 for refunds above the captured amount",
            ], reviewer: "codex", maxRounds: 2),
            runId: "20261003-110102-41b9", start: now.addingTimeInterval(-5 * 86400)
        )
        e.round(1, executorLines: ["[tool] Reading app/refunds/service.rb", "The check already exists in RefundService#validate!. No changes needed."],
                reviewerLines: reviewerLines(approved: true),
                verdict: Verdict(approved: true, summary: "The validation already existed and is covered by spec/refunds_spec.rb.", issues: []),
                noChanges: true)
        runs.append(e.build(finished: .approved, detail: "Approved in round 1: The validation already existed and is covered by spec/refunds_spec.rb."))

        return runs
    }

    // MARK: Changed files

    /// Changed files of the demo runs (their project folders do not exist). Same shape as `RunChanges.load`.
    nonisolated static func changes(record: RunRecord, round: Int?) async -> RunChanges.Result {
        func file(_ path: String, _ status: ChangedFile.Status, _ add: Int?, _ del: Int?) -> ChangedFile {
            // Files with a hand-written demo diff take their counts from it.
            if let counts = DemoDiffs.counts(runId: record.runId, round: round, path: path) {
                return ChangedFile(path: path, status: status, additions: counts.0, deletions: counts.1)
            }
            return ChangedFile(path: path, status: status, additions: add, deletions: del)
        }
        let byRound: [Int: [ChangedFile]]
        switch record.runId {
        case "20261007-180033-1109":
            byRound = [
                1: [file("fizzbuzz.py", .added, 18, 0), file("test_fizzbuzz.py", .added, 24, 0)],
                2: [file("fizzbuzz.py", .modified, 3, 3)],
            ]
            if round == nil { return .files([file("fizzbuzz.py", .added, 18, 0), file("test_fizzbuzz.py", .added, 24, 0)]) }
        case liveRunId:
            byRound = [1: [
                file("src/signup/Form.tsx", .modified, 21, 6),
                file("src/signup/validate.test.ts", .added, 42, 0),
                file("src/signup/validate.ts", .modified, 34, 2),
                file("public/icons/error.png", .added, nil, nil),
            ]]
        case robustRunId:
            byRound = [1: [file("Sources/Config/Loader.swift", .modified, 26, 4), file("Tests/LoaderTests.swift", .modified, 31, 0)]]
        case streamRunId:
            byRound = [
                1: [file("src/signup/Form.tsx", .modified, 21, 6), file("src/signup/validate.ts", .modified, 34, 2)],
                2: [file("src/signup/validate.ts", .modified, 2, 1), file("src/signup/validate.test.ts", .added, 42, 0)],
            ]
        case "20261006-150210-8c1e":
            byRound = [1: [file("importer/csv.py", .modified, 48, 31)], 2: [file("importer/csv.py", .modified, 9, 4)], 3: [file("importer/csv.py", .modified, 6, 6)]]
            if round == nil { return .files([file("importer/csv.py", .modified, 57, 35)]) }
        case "20261005-093011-a3f0":
            byRound = [1: [file("src/components/Header.astro", .modified, 12, 1), file("src/scripts/theme.ts", .added, 28, 0)]]
        default:
            byRound = [1: []]
        }
        if let round {
            return byRound[round].map { .files($0) } ?? .noCommit(round: round)
        }
        return .files(byRound.keys.sorted().flatMap { byRound[$0] ?? [] })
    }

    // MARK: Output samples

    static func executorLines(files: [String]) -> [String] {
        var lines = [
            "I'll start by reading the project structure.",
            "[tool] Listing files in .",
            "[tool] Reading README.md",
            "[tool] Searching for existing tests: **/test_*",
            "Found no test files, I'll create them next to the code.",
        ]
        for file in files {
            lines += ["[tool] Reading \(file)", "[tool] Editing \(file)", "[tool] status: Completed"]
        }
        lines += [
            "[tool] Running: python3 -m unittest -v",
            "DeprecationWarning: unittest.makeSuite() is deprecated and will be removed in Python 3.13", "!stderr",
            "test_fizz (test_fizzbuzz.TestFizzBuzz.test_fizz) ... ok",
            "test_buzz (test_fizzbuzz.TestFizzBuzz.test_buzz) ... ok",
            "----------------------------------------------------------------------",
            "Ran 4 tests in 0.001s", "", "OK",
            "Summary: changed \(files.joined(separator: ", ")).",
        ]
        return lines
    }

    static func reviewerLines(approved: Bool) -> [String] {
        [
            "I'll inspect the changes since the base commit.",
            "Ran git diff and read the changed files.",
            approved ? "Every acceptance criterion is met." : "One criterion is not met yet.",
            "<<<NOTCHESTRA_VERDICT",
            #"{"approved": \#(approved), "summary": "...", "issues": []}"#,
            "NOTCHESTRA_VERDICT>>>",
        ]
    }

    // MARK: Writing

    private static func write(_ run: DemoRun, to store: RunStore) {
        try? store.save(run.record)
        for (offset, event) in run.events {
            try? store.append(event, runId: run.record.runId, at: run.record.startedAt.addingTimeInterval(offset))
        }
        for file in run.files {
            try? store.write(file.contents, runId: run.record.runId, round: file.round, file: file.name)
        }
        for (_, event) in run.events {
            if case .verdict(let round, let verdict) = event { try? store.write(verdict, runId: run.record.runId, round: round) }
        }
    }

    /// Builds a plausible event sequence with timestamps.
    struct Builder {
        let config: ReviewLoopConfig
        let runId: String
        let start: Date
        private(set) var events: [(TimeInterval, RunEvent)] = []
        private(set) var files: [(round: Int, name: String, contents: String)] = []
        private var clock: TimeInterval = 0
        private var currentRound = 0
        private var lastVerdict: Verdict?

        init(config: ReviewLoopConfig, runId: String, start: Date) {
            self.config = config
            self.runId = runId
            self.start = start
            events.append((0, .runStarted(runId: runId, workflow: ReviewLoop.name)))
        }

        mutating func emit(_ event: RunEvent, after seconds: TimeInterval = 1) {
            clock += seconds
            events.append((clock, event))
        }

        mutating func startRound(_ round: Int) {
            currentRound = round
            emit(.roundStarted(round: round, maxRounds: config.maxRounds), after: 0.2)
        }

        /// Lines followed by "!stderr" are emitted on stderr.
        mutating func startAgent(_ id: String, _ role: AgentRole, lines: [String]) {
            emit(.agentStarted(agentId: id, role: role), after: 0.2)
            let prompt = role == .executor
                ? ReviewLoopPrompts.executor(config: config, round: currentRound, feedback: lastVerdict)
                : ReviewLoopPrompts.reviewer(config: config, baseCommit: "02307236382b9ecaafb1b4ecc93654ef4c87ef1a")
            files.append((currentRound, RunStore.promptFile(role: role, attempt: 1), prompt))
            var index = 0
            while index < lines.count {
                let isStderr = index + 1 < lines.count && lines[index + 1] == "!stderr"
                emit(.agentOutput(agentId: id, line: lines[index], stream: isStderr ? .stderr : .stdout), after: 2)
                index += isStderr ? 2 : 1
            }
            files.append((currentRound, role == .executor ? "executor-output.txt" : "reviewer-output.txt",
                          lines.filter { $0 != "!stderr" }.joined(separator: "\n")))
        }

        /// An agent whose output went through the stream-json parser: typed lines (tool, command, error).
        mutating func startAgent(_ id: String, _ role: AgentRole, display: [AgentDisplayLine]) {
            emit(.agentStarted(agentId: id, role: role), after: 0.2)
            let prompt = role == .executor
                ? ReviewLoopPrompts.executor(config: config, round: currentRound, feedback: lastVerdict)
                : ReviewLoopPrompts.reviewer(config: config, baseCommit: "02307236382b9ecaafb1b4ecc93654ef4c87ef1a")
            files.append((currentRound, RunStore.promptFile(role: role, attempt: 1), prompt))
            for line in display {
                emit(.agentOutput(agentId: id, line: line.text, stream: line.stream, kind: line.kind), after: 1.5)
            }
            files.append((currentRound, role == .executor ? "executor-output.txt" : "reviewer-output.txt",
                          display.filter { $0.kind == .text }.map(\.text).joined(separator: "\n")))
        }

        mutating func setVerdict(_ verdict: Verdict) {
            lastVerdict = verdict
        }

        mutating func finishAgent(_ id: String, exitCode: Int32) {
            let started = events.last { if case .agentStarted(id, _) = $0.1 { true } else { false } }?.0 ?? clock
            emit(.agentFinished(agentId: id, exitCode: exitCode, duration: .seconds(clock + 1 - started)), after: 1)
        }

        mutating func round(
            _ round: Int, executorLines: [String], reviewerLines: [String], verdict: Verdict,
            reviewerWarning: [PermissionDenial] = [], noChanges: Bool = false
        ) {
            startRound(round)
            startAgent(config.executor, .executor, lines: executorLines)
            finishAgent(config.executor, exitCode: 0)
            if noChanges { emit(.warning(.noChanges(round: round)), after: 0.5) }
            startAgent(config.reviewer, .reviewer, lines: reviewerLines)
            if !reviewerWarning.isEmpty {
                emit(.warning(.permissionDenied(agentId: config.reviewer, role: .reviewer, round: round, denials: reviewerWarning)))
            }
            finishAgent(config.reviewer, exitCode: 0)
            emit(.verdict(round: round, verdict), after: 0.1)
            lastVerdict = verdict
        }

        func build(finished outcome: RunOutcome?, detail: String? = nil) -> DemoRun {
            var events = events
            let end = (events.last?.0 ?? 0) + 0.5
            if let outcome { events.append((end, .runFinished(outcome))) }
            let record = RunRecord(
                runId: runId, workflow: ReviewLoop.name, config: config, startedAt: start,
                finishedAt: outcome == nil ? nil : start.addingTimeInterval(end), outcome: outcome, detail: detail,
                rounds: currentRound, branch: "notchestra/\(runId)", baseCommit: "02307236382b9ecaafb1b4ecc93654ef4c87ef1a"
            )
            return DemoRun(record: record, events: events, files: files)
        }
    }
}
#endif
