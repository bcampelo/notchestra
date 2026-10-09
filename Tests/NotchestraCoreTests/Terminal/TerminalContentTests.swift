import Foundation
import Testing
@testable import NotchestraCore

@Suite struct TerminalContentTests {
    private func transcript(_ events: [RunEvent]) -> RunTranscript {
        var transcript = RunTranscript()
        for event in events { transcript.apply(event) }
        return transcript
    }

    private let kiro = TerminalTab.agent(agentId: "kiro", role: .executor)
    private let claude = TerminalTab.agent(agentId: "claude", role: .reviewer)

    private let twoRounds: [RunEvent] = [
        .roundStarted(round: 1, maxRounds: 3),
        .agentStarted(agentId: "kiro", role: .executor),
        .agentOutput(agentId: "kiro", line: "editing"),
        .agentOutput(agentId: "kiro", line: "warning: slow", stream: .stderr),
        .agentFinished(agentId: "kiro", exitCode: 0, duration: .seconds(2)),
        .agentStarted(agentId: "claude", role: .reviewer),
        .agentOutput(agentId: "claude", line: "no verdict"),
        .agentFinished(agentId: "claude", exitCode: 0, duration: .seconds(1)),
        .agentStarted(agentId: "claude", role: .reviewer),
        .agentOutput(agentId: "claude", line: "verdict now"),
        .agentFinished(agentId: "claude", exitCode: 0, duration: .seconds(1)),
        .roundStarted(round: 2, maxRounds: 3),
        .agentStarted(agentId: "kiro", role: .executor),
        .agentOutput(agentId: "kiro", line: "fixing"),
    ]

    @Test func tabsPerAgentAndRoleThenPrompt() {
        let t = transcript(twoRounds)
        let tabs = TerminalContent.tabs(in: t, round: nil)
        #expect(tabs.map(\.tab) == [kiro, claude, .prompt])
        #expect(tabs.map(\.tab.title) == ["kiro · executor", "claude · revisor", "Prompt"])
        #expect(tabs.map(\.tab.channelTitle) == ["kiro · exec", "claude · rev", "Prompt"])
        #expect(tabs[0].isRunning)
        #expect(!tabs[1].isRunning)
        #expect(TerminalContent.tabs(in: t, round: 2).map(\.tab) == [kiro, .prompt])
        #expect(TerminalContent.tabs(in: RunTranscript(), round: nil).isEmpty)
    }

    @Test func sameAgentInBothRolesHasTwoTabs() {
        let t = transcript([
            .roundStarted(round: 1, maxRounds: 1),
            .agentStarted(agentId: "kiro", role: .executor),
            .agentFinished(agentId: "kiro", exitCode: 0, duration: .seconds(1)),
            .agentStarted(agentId: "kiro", role: .reviewer),
        ])
        #expect(TerminalContent.tabs(in: t, round: nil).map(\.tab.title) == ["kiro · executor", "kiro · revisor", "Prompt"])
    }

    @Test func defaultTabIsTheRunningAgentOrTheLastOne() {
        let t = transcript(twoRounds)
        #expect(TerminalContent.defaultTab(in: t, round: nil) == kiro)
        #expect(TerminalContent.defaultTab(in: t, round: 1) == claude)
        #expect(TerminalContent.defaultTab(in: RunTranscript(), round: nil) == nil)
        // A picked tab missing from the round falls back to the default.
        #expect(TerminalContent.resolve(claude, in: t, round: 2) == kiro)
        #expect(TerminalContent.resolve(.prompt, in: t, round: 2) == .prompt)
        #expect(TerminalContent.resolve(claude, in: t, round: nil) == claude)
    }

    @Test func linesHaveHeadersStreamsAndRetries() {
        let t = transcript(twoRounds)
        #expect(TerminalContent.lines(of: kiro, in: t, round: nil) == [
            .init(.header, "Rodada 1"),
            .init(.stdout, "editing"),
            .init(.stderr, "warning: slow"),
            .init(.header, "Rodada 2"),
            .init(.stdout, "fixing"),
        ])
        #expect(TerminalContent.lines(of: claude, in: t, round: 1).map(\.text) == [
            "Rodada 1", "no verdict", "Rodada 1 · nova tentativa", "verdict now",
        ])
        #expect(TerminalContent.lineCount(of: kiro, in: t, round: nil) == 5)
        #expect(TerminalContent.lineCount(of: kiro, in: t, round: 2) == 2)
        #expect(TerminalContent.lineCount(of: .prompt, in: t, round: nil) == 0)
    }

    @Test func failedExecutionEndsWithItsExitCode() {
        let t = transcript([
            .roundStarted(round: 1, maxRounds: 1),
            .agentStarted(agentId: "claude", role: .reviewer),
            .agentOutput(agentId: "claude", line: "Failed to authenticate"),
            .agentFinished(agentId: "claude", exitCode: 1, duration: .seconds(1)),
        ])
        #expect(TerminalContent.lines(of: claude, in: t, round: nil).last == .init(.failure, "Saiu com código 1"))
        #expect(TerminalContent.lineCount(of: claude, in: t, round: nil) == 3)
        #expect(TerminalContent.tabs(in: t, round: nil)[0].hasFailure)
    }

    @Test func linesFromAnOffsetMatchTheFullList() {
        let t = transcript(twoRounds)
        let all = TerminalContent.lines(of: kiro, in: t, round: nil)
        for offset in 0...all.count + 1 {
            #expect(TerminalContent.lines(of: kiro, in: t, round: nil, from: offset) == Array(all.dropFirst(offset)))
        }
    }

    @Test func contentOnlyGrowsWhileTheRunGoesOn() {
        // Each prefix of the events gives a prefix of the final content: the view can append.
        var t = RunTranscript()
        var previous: [TerminalLine] = []
        for event in twoRounds {
            t.apply(event)
            let lines = TerminalContent.lines(of: kiro, in: t, round: nil)
            #expect(Array(lines.prefix(previous.count)) == previous)
            previous = lines
        }
    }

    @Test func promptTabListsEveryExecution() {
        let t = transcript(twoRounds)
        let lines = TerminalContent.promptLines(in: t, round: 1, prompts: [0: "Do it\n\nwell", 1: "Review"])
        #expect(lines == [
            .init(.header, "kiro · executor · Rodada 1"),
            .init(.prompt, "Do it"), .init(.prompt, ""), .init(.prompt, "well"),
            .init(.prompt, ""),
            .init(.header, "claude · revisor · Rodada 1"),
            .init(.prompt, "Review"),
            .init(.prompt, ""),
            .init(.header, "claude · revisor · Rodada 1 · nova tentativa"),
            .init(.failure, "Prompt não encontrado na pasta da execução."),
        ])
    }

    @Test func promptsAreReadFromTheRoundFolder() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("terminal-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let store = RunStore(root: root)
        try store.write("exec prompt", runId: "r", round: 1, file: "executor-prompt.md")
        try store.write("retry prompt", runId: "r", round: 1, file: "reviewer-retry-prompt.md")
        let t = transcript(twoRounds)
        let prompts = store.prompts(runId: "r", segments: t.segments(round: 1))
        #expect(prompts == [0: "exec prompt", 2: "retry prompt"])
    }

    @Test func copyJoinsEveryLine() {
        #expect(TerminalContent.plainText([.init(.header, "Rodada 1"), .init(.stderr, "err"), .init(.stdout, "")]) == "Rodada 1\nerr\n")
    }
}
