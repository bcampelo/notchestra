import Foundation
import Testing
@testable import NotchestraCore

@Suite struct SessionQuitPolicyTests {
    private let launch = SessionLaunch(executable: "/bin/claude", arguments: [], environment: [], workingDirectory: "/p")

    private func session(_ agent: String, _ folder: String, alive: Bool = true) -> TerminalSession {
        var s = TerminalSession(agentId: agent, agentName: agent.capitalized, workingDirectory: "/Users/x/\(folder)")
        s.started(launch)
        if !alive { s.ended(.exited(code: 0)) }
        return s
    }

    @Test func quitsWithoutAskingWhenNothingRuns() {
        #expect(SessionQuitPolicy.decide(SessionList()) == .quit)
        #expect(SessionQuitPolicy.decide(SessionList([session("claude", "site", alive: false)])) == .quit)
    }

    @Test func asksAndListsTheRunningSessions() {
        let list = SessionList([session("claude", "site"), session("kiro", "api"), session("claude", "old", alive: false)])
        guard case .ask(let title, let message) = SessionQuitPolicy.decide(list) else {
            Issue.record("expected ask")
            return
        }
        #expect(title == "Encerrar as 2 sessões abertas?")
        #expect(message.hasPrefix("Claude em site\nKiro em api\n\n"))
        #expect(!message.contains("old"))
        guard case .ask(let one, _) = SessionQuitPolicy.decide(SessionList([session("kiro", "api")])) else { return }
        #expect(one == "Encerrar a sessão aberta?")
    }

    @Test func longListsAreCut() {
        let list = SessionList((0..<7).map { session("kiro", "p\($0)") })
        guard case .ask(_, let message) = SessionQuitPolicy.decide(list) else { return }
        #expect(message.contains("e mais 2"))
        #expect(!message.contains("p5"))
    }

    @Test func endBanner() {
        var s = session("claude", "site")
        #expect(s.endBanner == nil)
        s.ended(.exited(code: 2))
        #expect(s.endBanner?.text == "Saiu com código 2." && s.endBanner?.isError == true)
        var ok = session("claude", "site")
        ok.ended(.exited(code: 0))
        #expect(ok.endBanner?.isError == false)
        var stopped = session("claude", "site")
        stopped.stopRequested()
        stopped.ended(.signaled(signal: SIGTERM))
        #expect(stopped.endBanner?.text == "Sessão encerrada.")
        var failed = TerminalSession(agentId: "a", agentName: "A", workingDirectory: "/p")
        failed.failedToStart("claude não foi encontrado no PATH do shell.")
        #expect(failed.endBanner?.text == "Não foi possível abrir o agente. claude não foi encontrado no PATH do shell.")
    }
}
