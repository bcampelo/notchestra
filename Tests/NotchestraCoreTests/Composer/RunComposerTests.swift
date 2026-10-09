import Foundation
import Testing
@testable import NotchestraCore

@Suite struct RunComposerTests {
    private let catalog = AgentCatalog(agents: [
        AgentDefinition(id: "kiro", name: "Kiro", executable: "kiro-cli", arguments: ["{prompt}"], timeoutSeconds: 60),
        AgentDefinition(id: "claude", name: "Claude", executable: "claude", arguments: ["{prompt}"], timeoutSeconds: 60),
    ])
    private let installed: [String: AgentAvailability] = [
        "kiro": .installed(path: "/bin/kiro-cli"), "claude": .installed(path: "/bin/claude"),
    ]

    private func ready(_ dir: TempDir, filled: Bool = true) -> (RunComposer, ProjectReadiness) {
        let composer = RunComposer(
            directory: dir.url.path, task: filled ? "Do it" : "", criteria: ["Tests pass"],
            executor: "kiro", reviewer: "claude", maxRounds: 3
        )
        return (composer, ProjectReadiness(path: dir.url.path, state: .clean, branch: "main"))
    }

    // MARK: Criteria

    @Test func swapsExecutorAndReviewer() {
        var composer = RunComposer(executor: "kiro", reviewer: "claude")
        composer.swapAgents()
        #expect(composer.executor == "claude" && composer.reviewer == "kiro")
        var empty = RunComposer(executor: "kiro")
        empty.swapAgents()
        #expect(empty.executor.isEmpty && empty.reviewer == "kiro")
    }

    @Test func alwaysHasOneCriterionRow() {
        var composer = RunComposer()
        #expect(composer.criteria == [""])
        composer.removeCriterion(at: 0)
        #expect(composer.criteria == [""])
        composer.setCriteria([])
        #expect(composer.criteria == [""])
    }

    @Test func addsAfterARowAndRemoves() {
        var composer = RunComposer(criteria: ["A", "C"])
        #expect(composer.addCriterion(after: 0) == 1)
        composer.setCriterion("B", at: 1)
        #expect(composer.criteria == ["A", "B", "C"])
        #expect(composer.addCriterion() == 3)
        composer.removeCriterion(at: 0)
        #expect(composer.criteria == ["B", "C", ""])
        composer.removeCriterion(at: 9)
        #expect(composer.criteria.count == 3)
    }

    @Test func pastedListBecomesOneRowPerLine() {
        var composer = RunComposer(criteria: ["First", "x", "Last"])
        composer.setCriterion("- Two\n\n* Three\n", at: 1)
        #expect(composer.criteria == ["First", "Two", "Three", "Last"])
    }

    @Test func filledCriteriaSkipEmptyRows() {
        let composer = RunComposer(criteria: ["  Tests pass ", "", "   ", "- Lint is clean"])
        #expect(composer.filledCriteria == ["Tests pass", "Lint is clean"])
    }

    @Test func countsTaskCharacters() {
        #expect(RunComposer(task: "Olá, café").taskCharacterCount == 9)
    }

    // MARK: Templates

    @Test func templateRoundTrip() {
        let composer = RunComposer(
            directory: "/tmp", task: "  Fix the bug \n", criteria: ["Tests pass", ""],
            executor: "kiro", reviewer: "claude", maxRounds: 4
        )
        let withoutProject = composer.template(named: " Bug fix ", includingProject: false)
        #expect(withoutProject.name == "Bug fix")
        #expect(withoutProject.task == "Fix the bug")
        #expect(withoutProject.criteria == ["Tests pass"])
        #expect(withoutProject.workingDirectory == nil)
        #expect(composer.template(named: "x", includingProject: true).workingDirectory == composer.resolvedDirectory)

        var other = RunComposer(directory: "/keep")
        other.apply(withoutProject)
        #expect(other.directory == "/keep")
        #expect(other.task == "Fix the bug" && other.criteria == ["Tests pass"])
        #expect(other.executor == "kiro" && other.reviewer == "claude" && other.maxRounds == 4)

        other.apply(RunTemplate(name: "p", task: "t", criteria: [], executor: "a", reviewer: "b", maxRounds: 2, workingDirectory: "/proj"))
        #expect(other.directory == "/proj")
        #expect(other.criteria == [""])
    }

    // MARK: Blockers

    @Test func readyComposerHasNoBlockersAndMakesTheConfig() throws {
        let dir = try TempDir()
        let (composer, project) = ready(dir)
        #expect(composer.blockers(catalog: catalog, project: project, availability: installed, runInProgress: false).isEmpty)
        let config = try #require(composer.makeConfig(catalog: catalog, project: project, availability: installed, runInProgress: false))
        #expect(config.workingDirectory == dir.url.path)
        #expect(config.acceptanceCriteria == ["Tests pass"])
        #expect(config.maxRounds == 3)
    }

    @Test func emptyFieldsOnlyDisable() {
        let blockers = RunComposer().blockers(catalog: catalog, project: nil, availability: [:], runInProgress: false)
        #expect(!blockers.isEmpty)
        #expect(blockers.allSatisfy { $0.isEmptyField })
    }

    @Test func waitsForTheProjectCheckOfTheCurrentFolder() throws {
        let dir = try TempDir()
        let other = try TempDir()
        let (composer, _) = ready(dir)
        let stale = ProjectReadiness(path: other.url.path, state: .clean)
        #expect(composer.readiness(stale) == nil)
        #expect(composer.blockers(catalog: catalog, project: stale, availability: installed, runInProgress: false) == [.checkingProject])
    }

    @Test func dirtyOrNonRepositoryFoldersBlock() throws {
        let dir = try TempDir()
        let (composer, _) = ready(dir)
        for state: ProjectReadiness.State in [.dirty(files: ["a.txt"]), .notARepository, .noCommits, .notFound] {
            let project = ProjectReadiness(path: dir.url.path, state: state)
            #expect(composer.blockers(catalog: catalog, project: project, availability: installed, runInProgress: false) == [.project(state)])
            #expect(composer.makeConfig(catalog: catalog, project: project, availability: installed, runInProgress: false) == nil)
        }
    }

    @Test func missingAgentsAndARunningRunBlock() throws {
        let dir = try TempDir()
        let (composer, project) = ready(dir)
        let availability: [String: AgentAvailability] = ["kiro": .installed(path: "/bin/kiro-cli"), "claude": .notFound]
        #expect(composer.blockers(catalog: catalog, project: project, availability: availability, runInProgress: true)
            == [.runInProgress, .agentNotFound("claude")])
    }

    @Test func notchestraRepositoryIsAWarningNotABlocker() throws {
        let dir = try TempDir()
        let (composer, _) = ready(dir)
        let project = ProjectReadiness(path: dir.url.path, state: .clean, isNotchestraRepository: true)
        #expect(composer.warnings(project: project) == [.notchestraRepository])
        #expect(composer.blockers(catalog: catalog, project: project, availability: installed, runInProgress: false).isEmpty)
    }

    @Test func defaultsPickDifferentAgents() {
        var composer = RunComposer(executor: "gone")
        composer.applyDefaults(from: catalog)
        #expect(composer.executor == "kiro" && composer.reviewer == "claude")
    }
}
