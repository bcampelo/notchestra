import Foundation
import Testing
@testable import NotchestraCore

/// Building agents.json, routing.json and models.json from what was detected, with the bundled
/// examples/agents.json as templates.
@Suite struct AgentSetupTests {
    let templates: AgentCatalog

    init() throws {
        templates = try AgentCatalog.load(from: TestSupport.repoRoot.appendingPathComponent("examples/agents.json"))
    }

    static func cli(_ id: String) -> KnownCLI { KnownCLI.all.first { $0.id == id }! }

    static func found(_ id: String, login: CLIDetection.Login = .loggedIn(detail: nil), models: [String]? = nil) -> CLIDetection {
        CLIDetection(cli: cli(id), path: "/bin/\(cli(id).executable)", version: "1.0", login: login, models: models)
    }

    static func missing(_ id: String) -> CLIDetection {
        CLIDetection(cli: cli(id), path: nil, version: nil, login: .notInstalled)
    }

    static let kiroModels = ["auto", "claude-opus-5", "claude-sonnet-5", "claude-haiku-4.5"]
    static let agyModels = ["gemini-3.8-flash-medium", "gemini-3.1-pro-high"]

    static var everything: [CLIDetection] {
        [Self.found("kiro", models: kiroModels), Self.found("claude"), Self.found("codex"), Self.found("agy", models: agyModels),
         Self.missing("cursor"), Self.missing("aider"), Self.missing("opencode"), Self.missing("amp")]
    }

    static func suggested(_ detections: [CLIDetection]) -> Set<String> {
        Set(detections.filter(\.isSuggested).map(\.id))
    }

    @Test func everyVerifiedCLIWithItsModelVariants() {
        let setup = AgentSetup.build(detections: Self.everything, selected: Self.suggested(Self.everything), templates: templates)
        // Same entries as the example, in the same order (seat and instrument follow this order).
        #expect(setup.catalog == templates)
        #expect(setup.agentsByCLI["kiro"] == ["kiro", "kiro-opus", "kiro-sonnet", "kiro-haiku"])
        #expect(setup.agentsByCLI["claude"] == ["claude", "claude-opus", "claude-sonnet", "claude-haiku"])
        #expect(setup.agentsByCLI["codex"] == ["codex"])
        #expect(setup.agentsByCLI["agy"] == ["gemini", "gemini-pro", "gemini-flash"])
        #expect(setup.skipped == [.notInstalled(cli: "cursor"), .notInstalled(cli: "aider"), .notInstalled(cli: "opencode"), .notInstalled(cli: "amp")])
        #expect(setup.warnings.isEmpty)
        #expect(setup.routing == RoutingPolicy.standard)
        #expect(setup.routing.unknownAgents(in: setup.catalog).isEmpty)
        #expect(Set(setup.models.profiles.keys) == Set(templates.agents.map(\.id)))
        #expect(setup.models.profiles["kiro-opus"] == ModelProfiles.standard.profiles["kiro-opus"])
        #expect(setup.catalog.validate().isEmpty)
    }

    @Test func variantsTheCLIDoesNotListStayOut() {
        let detections = [Self.found("kiro", models: ["auto", "claude-sonnet-5"]), Self.found("agy", models: ["gemini-3.1-pro-high"])]
        let setup = AgentSetup.build(detections: detections, selected: ["kiro", "agy"], templates: templates)
        #expect(setup.catalog.agents.map(\.id) == ["kiro", "kiro-sonnet", "gemini", "gemini-pro"])
        #expect(setup.skipped == [
            .modelNotOffered(agentId: "kiro-opus", model: "claude-opus-5"),
            .modelNotOffered(agentId: "kiro-haiku", model: "claude-haiku-4.5"),
            .modelNotOffered(agentId: "gemini-flash", model: "gemini-3.8-flash-medium"),
        ])
        // Without a list (the command failed, or Claude, which has none) every variant stays.
        let unlisted = AgentSetup.build(detections: [Self.found("kiro", models: nil), Self.found("claude")], selected: ["kiro", "claude"], templates: templates)
        #expect(unlisted.catalog.agents.count == 8)
    }

    @Test func routingKeepsOnlyTheAgentsThatExist() {
        let detections = [Self.found("kiro", models: Self.kiroModels), Self.found("claude"), Self.missing("codex"), Self.missing("agy")]
        let setup = AgentSetup.build(detections: detections, selected: Self.suggested(detections), templates: templates)
        let ids = Set(setup.catalog.agents.map(\.id))
        #expect(setup.routing.unknownAgents(in: setup.catalog).isEmpty)
        #expect(setup.routing.problems.isEmpty)
        #expect(setup.routing.maestro == ["claude-opus", "claude", "kiro-opus", "kiro"])
        #expect(setup.routing.executors.flatMap(\.agents).allSatisfy(ids.contains))
        #expect(setup.routing.reviewers.map(\.agents) == [["claude-sonnet", "claude-opus", "claude", "claude-haiku"]])
        #expect(setup.routing.conflictResolvers == ["kiro-opus", "kiro"])
        #expect(setup.roles.maestro == "claude-opus")
        #expect(setup.roles.reviewers.first == "claude-sonnet")
        #expect(Set(setup.models.profiles.keys) == ids)
    }

    @Test func reviewersOnlyStillGetAValidPolicyAndAWarning() {
        let detections = [Self.missing("kiro"), Self.found("claude"), Self.found("codex"), Self.missing("agy")]
        let setup = AgentSetup.build(detections: detections, selected: ["claude", "codex"], templates: templates)
        #expect(setup.warnings == [.noWriter])
        #expect(setup.routing.problems.isEmpty)
        #expect(setup.routing.executors == [RoutingPolicy.Rule(agents: setup.catalog.agents.map(\.id))])
        #expect(!setup.routing.conflictResolvers.isEmpty)
    }

    @Test func singleAgentAndNothingAtAll() {
        let one = AgentSetup.build(detections: [Self.found("codex")], selected: ["codex"], templates: templates)
        #expect(one.catalog.agents.map(\.id) == ["codex"])
        #expect(one.warnings == [.singleAgent, .noWriter])
        #expect(one.canWrite)

        let none = AgentSetup.build(detections: Self.everything, selected: [], templates: templates)
        #expect(none.catalog.agents.isEmpty)
        #expect(none.warnings == [.noAgents])
        #expect(!none.canWrite)
        #expect(none.skipped.prefix(4) == [.notSelected(cli: "kiro"), .notSelected(cli: "claude"), .notSelected(cli: "codex"), .notSelected(cli: "agy")])
    }

    @Test func unverifiedCLIsNeverEnterEvenWhenSelected() {
        let cursor = CLIDetection(cli: Self.cli("cursor"), path: "/bin/cursor-agent", version: "1", login: .notChecked)
        let setup = AgentSetup.build(detections: [cursor, Self.found("kiro", models: Self.kiroModels)], selected: ["cursor", "kiro"], templates: templates)
        #expect(setup.skipped == [.notVerified(cli: "cursor")])
        #expect(setup.agentsByCLI["cursor"] == nil)
    }

    @Test func loggedOutStartsUnselectedButCanBePicked() {
        let detections = [Self.found("kiro", models: Self.kiroModels), Self.found("codex", login: .loggedOut(detail: "Not logged in"))]
        #expect(Self.suggested(detections) == ["kiro"])
        let picked = AgentSetup.build(detections: detections, selected: ["kiro", "codex"], templates: templates)
        #expect(picked.agentsByCLI["codex"] == ["codex"])
    }

    @Test func modelFlag() {
        let agent = AgentDefinition(id: "a", name: "a", executable: "claude", arguments: ["-p", "{prompt}", "--model", "opus"], timeoutSeconds: 1)
        #expect(AgentSetup.modelFlag(of: agent) == "opus")
        let none = AgentDefinition(id: "a", name: "a", executable: "claude", arguments: ["-p", "{prompt}", "--model"], timeoutSeconds: 1)
        #expect(AgentSetup.modelFlag(of: none) == nil)
    }
}
