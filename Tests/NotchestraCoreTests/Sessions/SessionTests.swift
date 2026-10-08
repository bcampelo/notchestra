import Foundation
import Testing
@testable import NotchestraCore

@Suite struct SessionLaunchTests {
    private func agent(_ executable: String, interactive: [String]? = nil, env: [String: String]? = nil) -> AgentDefinition {
        AgentDefinition(
            id: "a", name: "A", executable: executable, arguments: ["-p", "{prompt}"],
            timeoutSeconds: 10, environment: env, interactiveArguments: interactive
        )
    }

    @Test func resolvesTheExecutableInTheShellPathAndUsesInteractiveArguments() throws {
        let dir = try TempDir()
        let launch = try SessionLaunch.make(
            agent: agent("sh", interactive: ["chat"]), directory: dir.url.path,
            searchPath: "/usr/bin:/bin", baseEnvironment: [:]
        )
        #expect(launch.executable == "/bin/sh")
        #expect(launch.arguments == ["chat"])
        #expect(launch.workingDirectory == dir.url.path)
        #expect(launch.commandLine == "sh chat")
    }

    @Test func noInteractiveArgumentsMeansNone() throws {
        let dir = try TempDir()
        let launch = try SessionLaunch.make(agent: agent("sh"), directory: dir.url.path, searchPath: "/bin", baseEnvironment: [:])
        #expect(launch.arguments.isEmpty)
    }

    @Test func environmentIsARealTerminalWithTheShellPath() throws {
        let dir = try TempDir()
        let base = ["HOME": "/Users/x", "NO_COLOR": "1", "TERM": "dumb", "XPC_SERVICE_NAME": "app", "LANG": "pt_BR.UTF-8"]
        let launch = try SessionLaunch.make(
            agent: agent("sh", env: ["CLAUDE_MODEL": "opus", "TERM": "screen"]), directory: dir.url.path,
            searchPath: "/opt/homebrew/bin:/bin", baseEnvironment: base
        )
        let env = Dictionary(uniqueKeysWithValues: launch.environment.map { entry in
            let parts = entry.split(separator: "=", maxSplits: 1).map(String.init)
            return (parts[0], parts[1])
        })
        #expect(env["PATH"] == "/opt/homebrew/bin:/bin")
        #expect(env["HOME"] == "/Users/x")
        #expect(env["NO_COLOR"] == nil)
        #expect(env["XPC_SERVICE_NAME"] == nil)
        #expect(env["COLORTERM"] == "truecolor")
        #expect(env["LANG"] == "pt_BR.UTF-8")
        #expect(env["PWD"] == dir.url.path)
        // The agent's own environment wins.
        #expect(env["TERM"] == "screen")
        #expect(env["CLAUDE_MODEL"] == "opus")
        #expect(launch.environment == launch.environment.sorted())
    }

    @Test func langDefaultsToUTF8() throws {
        let dir = try TempDir()
        let launch = try SessionLaunch.make(agent: agent("sh"), directory: dir.url.path, searchPath: "/bin", baseEnvironment: [:])
        #expect(launch.environment.contains("LANG=en_US.UTF-8"))
        #expect(launch.environment.contains("TERM=xterm-256color"))
    }

    @Test func missingExecutableOrFolder() throws {
        let dir = try TempDir()
        #expect(throws: SessionLaunch.Problem.executableNotFound("notchestra-missing-cli")) {
            try SessionLaunch.make(agent: agent("notchestra-missing-cli"), directory: dir.url.path, searchPath: "/bin", baseEnvironment: [:])
        }
        let gone = dir.file("gone").path
        #expect(throws: SessionLaunch.Problem.folderNotFound(gone)) {
            try SessionLaunch.make(agent: agent("sh"), directory: gone, searchPath: "/bin", baseEnvironment: [:])
        }
    }

    @Test func interactiveArgumentsAreOptionalInAgentsJSON() throws {
        let json = #"""
        {"agents": [
          {"id": "kiro", "name": "Kiro", "executable": "kiro-cli", "arguments": ["chat", "--no-interactive", "{prompt}"],
           "interactiveArguments": ["chat"], "output": {"format": "text"}, "timeoutSeconds": 10},
          {"id": "claude", "name": "Claude", "executable": "claude", "arguments": ["-p", "{prompt}"],
           "output": {"format": "text"}, "timeoutSeconds": 10}
        ]}
        """#
        let catalog = try JSONDecoder().decode(AgentCatalog.self, from: Data(json.utf8))
        #expect(catalog.agents[0].interactiveArguments == ["chat"])
        #expect(catalog.agents[1].interactiveArguments == nil)
        #expect(NewSessionDraft.commandLine(of: catalog.agents[0]) == "kiro-cli chat")
        #expect(NewSessionDraft.commandLine(of: catalog.agents[1]) == "claude")
    }

    @Test func editingAnAgentKeepsItsInteractiveArguments() throws {
        let original = agent("claude", interactive: ["--continue"])
        var draft = AgentDraft(original)
        draft.name = "Claude"
        #expect(draft.makeDefinition()?.interactiveArguments == ["--continue"])
    }
}

@Suite struct SessionExitTests {
    @Test func decodesTheWaitStatus() {
        #expect(SessionExit(waitStatus: 0) == .exited(code: 0))
        #expect(SessionExit(waitStatus: 1 << 8) == .exited(code: 1))
        #expect(SessionExit(waitStatus: 127 << 8) == .exited(code: 127))
        #expect(SessionExit(waitStatus: SIGTERM) == .signaled(signal: SIGTERM))
        #expect(SessionExit(waitStatus: SIGKILL) == .signaled(signal: SIGKILL))
        #expect(SessionExit(waitStatus: nil) == .unknown)
    }

    @Test func messages() {
        #expect(SessionExit.exited(code: 2).message == "Saiu com código 2")
        #expect(SessionExit.signaled(signal: SIGTERM).message == "Encerrado pelo sinal 15 (SIGTERM)")
        #expect(SessionExit.signaled(signal: 30).message == "Encerrado pelo sinal 30")
        #expect(SessionExit.exited(code: 0).isSuccess)
        #expect(!SessionExit.signaled(signal: SIGHUP).isSuccess)
    }

    /// The decoding matches what a real child reports to `waitpid`.
    @Test func matchesARealProcess() throws {
        func status(_ script: String) throws -> Int32 {
            var pid: pid_t = 0
            let args = ["/bin/sh", "-c", script]
            var argv = args.map { strdup($0) } + [nil]
            defer { argv.forEach { free($0) } }
            #expect(posix_spawn(&pid, "/bin/sh", nil, nil, &argv, nil) == 0)
            var status: Int32 = 0
            waitpid(pid, &status, 0)
            return status
        }
        #expect(SessionExit(waitStatus: try status("exit 3")) == .exited(code: 3))
        #expect(SessionExit(waitStatus: try status("kill -KILL $$")) == .signaled(signal: SIGKILL))
    }
}

@Suite struct TerminalSessionTests {
    private let t0 = Date(timeIntervalSince1970: 1_000)
    private let launch = SessionLaunch(executable: "/usr/local/bin/claude", arguments: [], environment: [], workingDirectory: "/p")

    private func session() -> TerminalSession {
        TerminalSession(agentId: "claude", agentName: "Claude Code", workingDirectory: "/Users/x/site", at: t0)
    }

    @Test func runsAndExits() {
        var s = session()
        #expect(s.status == .starting && s.isAlive && !s.isRunning)
        s.started(launch)
        #expect(s.status == .running && s.isRunning)
        #expect(s.commandLine == "claude")
        #expect(s.elapsed(at: t0.addingTimeInterval(65)) == 65)
        s.ended(.exited(code: 1), at: t0.addingTimeInterval(90))
        #expect(s.status == .exited(.exited(code: 1)))
        #expect(!s.isAlive)
        #expect(s.statusText == "Saiu com código 1")
        // The clock stops at the end.
        #expect(s.elapsed(at: t0.addingTimeInterval(500)) == 90)
        #expect(s.projectName == "site")
    }

    @Test func stopByTheUserIsNotAFailure() {
        var s = session()
        s.started(launch)
        s.stopRequested()
        #expect(s.status == .stopping && s.isAlive && !s.canRestart)
        s.ended(.signaled(signal: SIGTERM), at: t0.addingTimeInterval(5))
        #expect(s.status == .stopped)
        #expect(s.statusText == "Encerrada")
    }

    @Test func cleanExit() {
        var s = session()
        s.started(launch)
        s.ended(.exited(code: 0))
        #expect(s.statusText == "Terminou")
    }

    @Test func failedToStart() {
        var s = session()
        s.failedToStart("claude não foi encontrado", at: t0.addingTimeInterval(1))
        #expect(s.status == .failed("claude não foi encontrado"))
        #expect(!s.isAlive && s.canRestart)
        // A late start or exit does not change a failed session.
        s.started(launch)
        s.ended(.exited(code: 0))
        #expect(s.status == .failed("claude não foi encontrado"))
    }

    @Test func restartStartsTheClockOver() {
        var s = session()
        s.started(launch)
        s.title = "claude: fixing tests"
        s.ended(.exited(code: 1), at: t0.addingTimeInterval(30))
        s.restart(at: t0.addingTimeInterval(40))
        #expect(s.status == .starting)
        #expect(s.launchCount == 2)
        #expect(s.title == nil)
        #expect(s.elapsed(at: t0.addingTimeInterval(50)) == 10)
        // Restarting while running is allowed (the app kills the process first).
        s.started(launch)
        #expect(s.canRestart)
        s.restart(at: t0.addingTimeInterval(60))
        #expect(s.launchCount == 3)
    }

    @Test func listKeepsOrderAndPicksTheNextSelection() {
        var a = session(), b = session(), c = session()
        a.started(launch); b.started(launch); c.started(launch)
        var list = SessionList([a, b, c])
        list.update(b.id) { $0.ended(.exited(code: 0)) }
        #expect(list.alive.map(\.id) == [a.id, c.id])
        #expect(list[b.id]?.isAlive == false)
        #expect(list.remove(b.id) == c.id)
        #expect(list.remove(c.id) == a.id)
        #expect(list.remove(a.id) == nil)
        #expect(list.isEmpty)
    }

    @Test func sameAgentInTheSameFolderGetsANumber() {
        let a = session(), b = session()
        let other = TerminalSession(agentId: "claude", agentName: "Claude Code", workingDirectory: "/Users/x/api")
        let list = SessionList([a, b, other])
        #expect(list.displayName(of: a) == "Claude Code")
        #expect(list.displayName(of: b) == "Claude Code 2")
        #expect(list.displayName(of: other) == "Claude Code")
    }
}

@Suite struct NewSessionDraftTests {
    private let catalog = AgentCatalog(agents: [
        AgentDefinition(id: "kiro", name: "Kiro", executable: "kiro-cli", arguments: ["{prompt}"], timeoutSeconds: 1, interactiveArguments: ["chat"]),
        AgentDefinition(id: "claude", name: "Claude", executable: "claude", arguments: ["{prompt}"], timeoutSeconds: 1),
    ])

    @Test func blockers() {
        var draft = NewSessionDraft()
        #expect(draft.blockers(catalog: catalog, availability: [:], folderExists: false) == [.noAgent, .noFolder])
        draft.agentId = "kiro"
        draft.directory = "/nope"
        #expect(draft.blockers(catalog: catalog, availability: ["kiro": .notFound], folderExists: false)
            == [.agentNotFound(executable: "kiro-cli"), .folderNotFound])
        // Still being checked: not a blocker.
        #expect(draft.blockers(catalog: catalog, availability: [:], folderExists: true).isEmpty)
        #expect(draft.blockers(catalog: catalog, availability: ["kiro": .installed(path: "/bin/kiro-cli")], folderExists: true).isEmpty)
        #expect(NewSessionDraft.Blocker.agentNotFound(executable: "kiro-cli").message == "kiro-cli não foi encontrado no PATH do shell.")
    }

    @Test func defaultsToTheFirstInstalledAgent() {
        var draft = NewSessionDraft()
        draft.applyDefaults(from: catalog, availability: ["kiro": .notFound, "claude": .installed(path: "/x")])
        #expect(draft.agentId == "claude")
        draft.agentId = "kiro"
        draft.applyDefaults(from: catalog, availability: ["kiro": .notFound, "claude": .installed(path: "/x")])
        #expect(draft.agentId == "kiro") // A valid choice is kept.
        draft.agentId = "removed"
        draft.applyDefaults(from: catalog)
        #expect(draft.agentId == "kiro")
    }

    @Test func channelColors() {
        #expect(AgentChannel.of(agentId: "kiro") == .kiro)
        #expect(AgentChannel.of(agentId: "claude") == .claude)
        #expect(AgentChannel.of(agentId: "gemini") == .gemini)
        #expect(AgentChannel.of(agentId: "mine", executable: "agy") == .gemini)
        #expect(AgentChannel.of(agentId: "codex") == .codex)
        #expect(AgentChannel.of(agentId: "aider", executable: "aider") == .accent)
        #expect(AgentChannel.kiro.red == 0x8B && AgentChannel.kiro.green == 0x7C && AgentChannel.kiro.blue == 0xF6)
    }
}
