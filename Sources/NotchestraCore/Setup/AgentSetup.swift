import Foundation

/// The three files the first use assistant writes (agents.json, routing.json and models.json),
/// built from what was detected. Agent entries come from a template catalog (the bundled
/// `examples/agents.json`): the ones whose CLI was picked, minus model variants the CLI does not
/// offer. Routing and model profiles are the defaults narrowed to those agents.
public struct AgentSetup: Sendable, Equatable {
    /// Why a CLI or a template entry stayed out.
    public enum Skip: Sendable, Equatable {
        case notInstalled(cli: String)
        /// Installed, but its arguments were not checked on this machine (`docs/AGENTES.md`).
        case notVerified(cli: String)
        /// Installed and verified, but the user left it out (logged out ones start unchecked).
        case notSelected(cli: String)
        /// A model variant the CLI did not list (`kiro-cli chat --list-models`, `agy models`).
        case modelNotOffered(agentId: String, model: String)
    }

    public enum Warning: Sendable, Equatable {
        /// No agent at all: nothing to write.
        case noAgents
        /// One agent only: a task needs an executor and a different reviewer.
        case singleAgent
        /// No agent that edits files (the Claude and Codex entries only review): the reviewers
        /// will be asked to execute too.
        case noWriter
    }

    public let catalog: AgentCatalog
    public let routing: RoutingPolicy
    public let models: ModelProfiles
    /// Agent ids per CLI id, in catalog order.
    public let agentsByCLI: [String: [String]]
    public let skipped: [Skip]
    public let warnings: [Warning]

    /// Whether there is something to write.
    public var canWrite: Bool { !catalog.agents.isEmpty }

    /// `selected`: CLI ids the user kept (by default the suggested ones, `CLIDetection.isSuggested`).
    public static func build(detections: [CLIDetection], selected: Set<String>, templates: AgentCatalog) -> AgentSetup {
        var agents: [AgentDefinition] = []
        var byCLI: [String: [String]] = [:]
        var skipped: [Skip] = []
        let clis = detections.map(\.cli)

        for detection in detections {
            let cli = detection.cli
            guard detection.isInstalled else { skipped.append(.notInstalled(cli: cli.id)); continue }
            guard cli.verified else { skipped.append(.notVerified(cli: cli.id)); continue }
            guard selected.contains(cli.id) else { skipped.append(.notSelected(cli: cli.id)); continue }
            for template in templates.agents where KnownCLI.of(template, in: clis)?.id == cli.id {
                if let model = modelFlag(of: template), let offered = detection.models, !offered.contains(model) {
                    skipped.append(.modelNotOffered(agentId: template.id, model: model))
                    continue
                }
                agents.append(template)
                byCLI[cli.id, default: []].append(template.id)
            }
        }

        let ids = agents.map(\.id)
        let routing = narrowRouting(to: ids)
        var warnings: [Warning] = []
        if agents.isEmpty { warnings.append(.noAgents) }
        if agents.count == 1 { warnings.append(.singleAgent) }
        let writers = Set(RoutingPolicy.standard.allExecutors)
        if !agents.isEmpty, !ids.contains(where: writers.contains) { warnings.append(.noWriter) }

        let standard = ModelProfiles.standard
        let profiles = standard.profiles.filter { ids.contains($0.key) }
        return AgentSetup(
            catalog: AgentCatalog(agents: agents), routing: routing,
            models: ModelProfiles(profiles: profiles, creditPriceUSD: standard.creditPriceUSD),
            agentsByCLI: byCLI, skipped: skipped, warnings: warnings
        )
    }

    /// The value after `--model` in the arguments (`claude-opus-5`, `gemini-3.1-pro-high`).
    public static func modelFlag(of agent: AgentDefinition) -> String? {
        guard let index = agent.arguments.firstIndex(of: "--model"), index + 1 < agent.arguments.count else { return nil }
        return agent.arguments[index + 1]
    }

    /// The default policy keeping only `ids`. An empty list falls back to every agent, so the
    /// policy stays valid (the router never reviews with the executor itself).
    static func narrowRouting(to ids: [String]) -> RoutingPolicy {
        let present = Set(ids)
        let standard = RoutingPolicy.standard
        func keep(_ list: [String]) -> [String] { list.filter(present.contains) }
        func keep(_ rules: [RoutingPolicy.Rule]) -> [RoutingPolicy.Rule] {
            rules.compactMap { rule in
                var rule = rule
                rule.agents = keep(rule.agents)
                return rule.agents.isEmpty ? nil : rule
            }
        }
        var executors = keep(standard.executors)
        if executors.isEmpty { executors = [RoutingPolicy.Rule(agents: ids)] }
        var reviewers = keep(standard.reviewers)
        if reviewers.isEmpty { reviewers = [RoutingPolicy.Rule(agents: ids)] }
        var maestro = keep(standard.maestro)
        if maestro.isEmpty { maestro = ids }
        var resolvers = keep(standard.conflictResolvers)
        if resolvers.isEmpty { resolvers = executors.flatMap(\.agents) }
        return RoutingPolicy(
            maestro: maestro, executors: executors, reviewers: reviewers, conflictResolvers: unique(resolvers),
            maxParallel: standard.maxParallel, maxPerAgent: standard.maxPerAgent, agentLimits: [:],
            quotaLimitPercent: standard.quotaLimitPercent, followMaestroSuggestions: standard.followMaestroSuggestions
        )
    }

    private static func unique(_ ids: [String]) -> [String] {
        var seen = Set<String>()
        return ids.filter { seen.insert($0).inserted }
    }

    // MARK: Summary

    /// Who plans, who executes and who reviews, by agent id, for the summary before writing.
    public var roles: (maestro: String?, executors: [String], reviewers: [String]) {
        (
            routing.maestro.first,
            Self.unique(routing.executors.flatMap(\.agents)),
            Self.unique(routing.reviewers.flatMap(\.agents))
        )
    }
}
