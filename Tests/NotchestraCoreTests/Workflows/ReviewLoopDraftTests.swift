import Foundation
import Testing
@testable import NotchestraCore

@Suite struct ReviewLoopDraftTests {
    private let catalog = AgentCatalog(agents: ["kiro", "claude", "codex"].map {
        AgentDefinition(id: $0, name: $0, executable: $0, arguments: ["{prompt}"], timeoutSeconds: 10)
    })

    private func valid(in dir: TempDir) -> ReviewLoopDraft {
        ReviewLoopDraft(workingDirectory: dir.url.path, task: "  Do it \n", criteriaText: "", executor: "kiro", reviewer: "claude")
    }

    @Test func criteriaAreOnePerLine() {
        let draft = ReviewLoopDraft(criteriaText: "- first\n\n  * second  \n• third\nplain\n   \n")
        #expect(draft.criteria == ["first", "second", "third", "plain"])
    }

    @Test func defaultsPickDifferentAgents() {
        var draft = ReviewLoopDraft()
        draft.applyDefaults(from: catalog)
        #expect(draft.executor == "kiro")
        #expect(draft.reviewer == "claude")
    }

    @Test func defaultsKeepValidChoicesAndReplaceUnknownOnes() {
        var draft = ReviewLoopDraft(executor: "codex", reviewer: "gone")
        draft.applyDefaults(from: catalog)
        #expect(draft.executor == "codex")
        #expect(draft.reviewer == "kiro")
    }

    @Test func validDraftMakesAConfig() throws {
        let dir = try TempDir()
        var draft = valid(in: dir)
        draft.criteriaText = "Tests pass\n- No warnings"
        draft.maxRounds = 3
        #expect(draft.problems(catalog: catalog).isEmpty)
        let config = try #require(draft.makeConfig(catalog: catalog))
        #expect(config == ReviewLoopConfig(
            executor: "kiro", reviewer: "claude", maxRounds: 3, workingDirectory: dir.url.path,
            task: "Do it", acceptanceCriteria: ["Tests pass", "No warnings"], gitCheckpoints: true
        ))
    }

    @Test func emptyDraftListsEveryProblem() {
        #expect(ReviewLoopDraft(maxRounds: 0).problems(catalog: catalog)
            == [.missingDirectory, .missingTask, .missingExecutor, .missingReviewer, .invalidMaxRounds])
        #expect(ReviewLoopDraft().makeConfig(catalog: catalog) == nil)
    }

    @Test func detectsMissingFolderAndUnknownAgent() throws {
        let dir = try TempDir()
        var draft = valid(in: dir)
        draft.workingDirectory = dir.url.appendingPathComponent("nope").path
        draft.executor = "ghost"
        draft.reviewer = "ghost"
        #expect(draft.problems(catalog: catalog) == [.directoryNotFound, .unknownAgent("ghost"), .unknownAgent("ghost")])
    }

    @Test func aFileIsNotAFolder() throws {
        let dir = try TempDir()
        try "x".write(to: dir.file("f.txt"), atomically: true, encoding: .utf8)
        var draft = valid(in: dir)
        draft.workingDirectory = dir.file("f.txt").path
        #expect(draft.problems(catalog: catalog) == [.directoryNotFound])
    }
}
