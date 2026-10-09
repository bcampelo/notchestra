import Foundation
import Testing
@testable import NotchestraCore

/// The last "Testar" result feeds the router's "failed its last test".
@Suite struct AgentCheckLogTests {
    private let kiro = AgentDefinition(id: "kiro", name: "Kiro", executable: "kiro-cli", arguments: ["{prompt}"], timeoutSeconds: 60)
    private let claude = AgentDefinition(id: "claude", name: "Claude", executable: "claude", arguments: ["-p", "{prompt}"], timeoutSeconds: 60)

    @Test func failedTestMarksTheAgentUntilItPassesAgain() {
        var log = AgentCheckLog()
        #expect(!log.failedLastCheck(kiro))
        log.record(.failed(exitCode: 1, message: "Not logged in"), for: kiro)
        #expect(log.failedLastCheck(kiro))
        #expect(log.entry(for: kiro)?.summary == "exited with code 1")
        #expect(log.failedIds(in: AgentCatalog(agents: [kiro, claude])) == ["kiro"])
        log.record(.responded(reply: "OK", seconds: 2), for: kiro)
        #expect(!log.failedLastCheck(kiro))
        #expect(log.entry(for: kiro)?.summary == nil)
    }

    @Test func changingTheAgentForgetsTheOldResult() {
        var log = AgentCheckLog()
        log.record(.timedOut(seconds: 60), for: kiro)
        let edited = AgentDefinition(id: "kiro", name: "Kiro", executable: "/opt/bin/kiro-cli", arguments: ["{prompt}"], timeoutSeconds: 60)
        #expect(!log.failedLastCheck(edited))
        #expect(log.entry(for: edited) == nil)
        #expect(log.failedLastCheck(kiro))
    }

    @Test func savesAndLoadsAndAMissingFileIsEmpty() throws {
        let dir = try TempDir()
        let url = dir.file("agent-checks.json")
        #expect(AgentCheckLog.load(from: url) == AgentCheckLog())
        try AgentCheckLog.record(.notFound(executable: "claude"), for: claude, at: Date(timeIntervalSince1970: 1_000), url: url)
        try AgentCheckLog.record(.responded(reply: "OK", seconds: 1), for: kiro, url: url)
        let loaded = AgentCheckLog.load(from: url)
        #expect(loaded.failedLastCheck(claude))
        #expect(!loaded.failedLastCheck(kiro))
        #expect(loaded.entry(for: claude)?.date == Date(timeIntervalSince1970: 1_000))
        try "broken".write(to: url, atomically: true, encoding: .utf8)
        #expect(AgentCheckLog.load(from: url) == AgentCheckLog())
    }

    @Test func routerSkipsTheAgentThatFailedItsLastTest() {
        var log = AgentCheckLog()
        log.record(.emptyAnswer(message: nil), for: kiro)
        let catalog = AgentCatalog(agents: [kiro, claude])
        let statuses = Dictionary(uniqueKeysWithValues: catalog.agents.map {
            ($0.id, AgentStatus(isInstalled: true, failedLastCheck: log.failedLastCheck($0)))
        })
        let router = Router(policy: .standard, catalog: catalog, statuses: statuses)
        #expect(router.unavailability(of: "kiro") == .failedLastCheck)
        #expect(router.unavailability(of: "claude") == nil)
    }
}
