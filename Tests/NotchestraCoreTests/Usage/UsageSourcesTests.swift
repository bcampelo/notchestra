import Foundation
import Testing
@testable import NotchestraCore

/// Codex, agy and Kiro sources, with saved outputs and the fake usage command.
@Suite struct UsageSourcesTests {
    private let now = Date(timeIntervalSince1970: 1_791_507_600)

    private func fakeAgent(_ id: String, file: String? = nil, env: [String: String] = [:]) -> AgentDefinition {
        var environment = env
        if let file { environment["FAKE_USAGE_FILE"] = TestSupport.fixture("usage/\(file)") }
        return AgentDefinition(
            id: id, name: id, executable: TestSupport.fixture("fake-usage.sh"), arguments: ["{prompt}"],
            timeoutSeconds: 5, environment: environment
        )
    }

    // MARK: Codex

    @Test func codexReadsTheNewestEventWithWindows() async throws {
        let source = CodexUsageSource(sessionsDirectory: URL(fileURLWithPath: TestSupport.fixture("usage/codex-sessions")))
        let agent = AgentDefinition(id: "codex", name: "Codex", executable: "codex", arguments: [], timeoutSeconds: 5)
        let snapshot = try #require(await source.read(agent: agent, now: now).snapshot)
        #expect(snapshot.source == .codexSessions)
        #expect(snapshot.plan == "plus")
        #expect(snapshot.readAt == CodexUsageSource.parseDate("2026-09-14T21:49:59.957Z"))
        // The later "premium" event has no windows and is skipped.
        #expect(snapshot.windows == [
            UsageWindow(id: "primary", span: .fiveHours, usedPercent: 84, resetsAt: Date(timeIntervalSince1970: 1_789_956_000)),
            UsageWindow(id: "secondary", span: .week, usedPercent: 41.5, resetsAt: Date(timeIntervalSince1970: 1_790_380_000)),
        ])
    }

    @Test func codexOlderFormatAndMissingFolder() throws {
        let data = try Data(contentsOf: URL(fileURLWithPath: TestSupport.fixture("usage/codex-sessions/2026/06/24/rollout-2026-06-24T08-35-03-test.jsonl")))
        let snapshot = try #require(CodexUsageSource.parse(data, agentId: "codex"))
        let window = try #require(snapshot.windows.first)
        #expect(window.span == .month)
        #expect(window.resetsAt == snapshot.readAt.addingTimeInterval(3600))
        #expect(snapshot.plan == "free")
        #expect(CodexUsageSource.parse(Data(#"{"type":"session_meta"}"#.utf8), agentId: "c") == nil)
    }

    @Test func codexWithoutSessionsHasNoDataYet() async throws {
        let dir = try TempDir()
        let agent = AgentDefinition(id: "codex", name: "Codex", executable: "codex", arguments: [], timeoutSeconds: 5)
        #expect(await CodexUsageSource(sessionsDirectory: dir.url.appendingPathComponent("none")).read(agent: agent, now: now) == .unavailable(.noDataYet))
    }

    // MARK: agy

    @Test func agyParsesGroupsAndBucketsWithTheRightArguments() async throws {
        let scratch = try TempDir()
        let args = scratch.file("args")
        let agent = fakeAgent("gemini", file: "agy-usage.json", env: ["FAKE_ARGS_FILE": args.path])
        let snapshot = try #require(await AgyUsageSource(runner: TestSupport.runner()).read(agent: agent, now: now).snapshot)
        #expect(try String(contentsOf: args, encoding: .utf8) == "-p\n/usage\n--output-format\njson\n")
        #expect(snapshot.source == .agyUsageCommand)
        #expect(snapshot.readAt == now)
        #expect(snapshot.windows.map(\.id) == ["gemini-weekly", "3p-weekly"])
        #expect(snapshot.windows.map(\.name) == ["Gemini Models", "Claude and GPT models"])
        #expect(snapshot.windows.allSatisfy { $0.span == .week })
        #expect(abs(snapshot.windows[0].usedPercent - 32.296) < 0.01)
        #expect(snapshot.windows[1].usedPercent == 0)
        #expect(snapshot.windows[0].resetsAt == CodexUsageSource.parseDate("2026-10-15T18:14:08Z"))
    }

    @Test func agyFailuresBecomeProblems() async throws {
        let source = AgyUsageSource(runner: TestSupport.runner(), timeoutSeconds: 1)
        let failing = fakeAgent("gemini", env: ["FAKE_EXIT_CODE": "1", "FAKE_ERROR_MESSAGE": "Please sign in with agy first."])
        #expect(await source.read(agent: failing, now: now) == .unavailable(.commandFailed("Please sign in with agy first.")))
        let slow = fakeAgent("gemini", file: "agy-usage.json", env: ["FAKE_SLEEP": "5"])
        #expect(await source.read(agent: slow, now: now) == .unavailable(.commandFailed("no answer after 1 s")))
        let other = fakeAgent("gemini", file: "kiro-usage.txt")
        #expect(await source.read(agent: other, now: now) == .unavailable(.unrecognizedOutput))
        let missing = AgentDefinition(id: "gemini", name: "Gemini", executable: "no-such-agy-cli", arguments: [], timeoutSeconds: 5)
        #expect(await source.read(agent: missing, now: now) == .unavailable(.notInstalled(executable: "no-such-agy-cli")))
    }

    // MARK: Kiro

    @Test func kiroParsesCreditsResetAndPlan() async throws {
        let scratch = try TempDir()
        let args = scratch.file("args")
        let agent = fakeAgent("kiro", file: "kiro-usage.txt", env: ["FAKE_ARGS_FILE": args.path])
        let snapshot = try #require(await KiroUsageSource(runner: TestSupport.runner()).read(agent: agent, now: now).snapshot)
        #expect(try String(contentsOf: args, encoding: .utf8) == "chat\n--no-interactive\n/usage\n")
        #expect(snapshot.plan == "KIRO POWER")
        #expect(snapshot.source == .kiroUsageCommand)
        let window = try #require(snapshot.windows.first)
        #expect(window.id == "credits")
        #expect(window.span == .month)
        #expect(window.usedPercent == 11)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        #expect(window.resetsAt == calendar.date(from: DateComponents(year: 2026, month: 11, day: 1)))
    }

    @Test func kiroComputesThePercentWhenMissingAndRejectsOtherText() throws {
        let text = "\u{1B}[1mEstimated Usage\u{1B}[0m | resets on 2026-11-01\nCredits (2,500.5 of 5,000 covered in plan)\n"
        let snapshot = try #require(KiroUsageSource.parse(text, agentId: "kiro", readAt: now, timeZone: TimeZone(identifier: "UTC")!))
        #expect(snapshot.windows.first?.usedPercent == 50.01)
        #expect(snapshot.plan == nil)
        #expect(snapshot.windows.first?.resetsAt == Date(timeIntervalSince1970: 1_793_491_200))
        #expect(KiroUsageSource.parse("You are not logged in.", agentId: "kiro", readAt: now) == nil)
    }

    // MARK: Reader and board

    @Test func readerPicksTheSourceByExecutable() async throws {
        let reader = UsageReader(sources: [AgyUsageSource(runner: TestSupport.runner()), KiroUsageSource(runner: TestSupport.runner())])
        let custom = AgentDefinition(id: "ollama", name: "Ollama", executable: "ollama", arguments: [], timeoutSeconds: 5)
        let codex = AgentDefinition(id: "codex", name: "Codex", executable: "codex", arguments: [], timeoutSeconds: 5)
        // Fake executables: pick by id.
        let gemini = fakeAgent("gemini", file: "agy-usage.json")
        let kiro = fakeAgent("kiro", file: "kiro-usage.txt")
        let all = await reader.readAll([custom, codex, gemini, kiro], now: now)
        #expect(all["ollama"] == .unavailable(.unsupported))
        #expect(all["codex"] == .unavailable(.unsupported)) // No Codex source in this reader.
        #expect(all["gemini"]?.snapshot?.source == .agyUsageCommand)
        #expect(all["kiro"]?.snapshot?.source == .kiroUsageCommand)
    }

    @Test func boardKeepsTheLastSnapshotWhenAReadFails() {
        let snapshot = UsageSnapshot(agentId: "kiro", windows: [UsageWindow(id: "credits", span: .month, usedPercent: 90, resetsAt: nil)], source: .kiroUsageCommand, readAt: now)
        var board = UsageBoard()
        let kiro = AgentDefinition(id: "kiro", name: "Kiro", executable: "kiro-cli", arguments: [], timeoutSeconds: 5)
        #expect(board.needsRefresh(kiro, now: now))
        board.apply(.snapshot(snapshot), agentId: "kiro", at: now)
        #expect(!board.needsRefresh(kiro, now: now.addingTimeInterval(9 * 60)))
        #expect(board.needsRefresh(kiro, now: now.addingTimeInterval(10 * 60)))

        board.apply(.unavailable(.commandFailed("timeout")), agentId: "kiro", at: now.addingTimeInterval(60 * 60))
        #expect(board["kiro"]?.snapshot == snapshot)
        #expect(board["kiro"]?.problem == .commandFailed("timeout"))
        #expect(board.snapshots["kiro"]?.isStale(now: now.addingTimeInterval(60 * 60)) == true)

        board.apply(.unavailable(.statusLineNotEnabled), agentId: "kiro", at: now)
        #expect(board["kiro"]?.snapshot == nil)
        board.keep(only: [])
        #expect(board.entries.isEmpty)
        let custom = AgentDefinition(id: "x", name: "X", executable: "ollama", arguments: [], timeoutSeconds: 5)
        #expect(!board.needsRefresh(custom, now: now))
    }
}

@Suite struct UsageSourceGroupTests {
    @Test func variantsOfOneCLIShareAGroupInCatalogOrder() {
        func agent(_ id: String, _ executable: String) -> AgentDefinition {
            AgentDefinition(id: id, name: id, executable: executable, arguments: ["{prompt}"], timeoutSeconds: 1)
        }
        let groups = UsageSources.groups([
            agent("kiro", "kiro-cli"), agent("claude-opus", "claude"), agent("other", "foo"),
            agent("kiro-opus", "kiro-cli"), agent("claude", "claude"),
        ])
        #expect(groups.map(\.kind) == [.kiroUsageCommand, .claudeStatusLine])
        #expect(groups.map { $0.agents.map(\.id) } == [["kiro", "kiro-opus"], ["claude-opus", "claude"]])
    }
}
