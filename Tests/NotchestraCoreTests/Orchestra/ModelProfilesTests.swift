import Foundation
import Testing
@testable import NotchestraCore

@Suite struct ModelProfilesTests {
    private static func agent(_ id: String, _ executable: String, model: String? = nil) -> AgentDefinition {
        AgentDefinition(id: id, name: id, executable: executable, arguments: ["{prompt}"], timeoutSeconds: 1, model: model)
    }

    @Test func standardLevelsFollowTheSpec() throws {
        let p = ModelProfiles.standard.profiles
        for id in ["claude-opus", "kiro-opus", "gemini-pro"] {
            #expect(TaskKind.allCases.allSatisfy { p[id]?.level(for: $0) == 3 }, "\(id)")
        }
        for id in ["claude-sonnet", "kiro-sonnet"] {
            let sonnet = try #require(p[id])
            #expect(sonnet.level(for: .code) == 3 && sonnet.level(for: .ui) == 3)
            #expect([TaskKind.refactor, .tests, .docs, .research].allSatisfy { sonnet.level(for: $0) == 2 })
        }
        for id in ["claude-haiku", "kiro-haiku", "gemini-flash"] {
            let small = try #require(p[id])
            #expect(small.level(for: .docs) == 2 && small.level(for: .research) == 2)
            #expect([TaskKind.code, .refactor, .tests, .ui].allSatisfy { small.level(for: $0) == 1 })
        }
        // Kiro variants keep the level of their model and are billed in credits.
        #expect(p["kiro-opus"]?.levels == p["claude-opus"]?.levels)
        #expect(p["kiro-sonnet"]?.unit == .credits)
        #expect(ModelProfiles.standard.problems.isEmpty)
    }

    @Test func everyExampleAgentHasAProfile() throws {
        let catalog = try AgentCatalog.load(from: TestSupport.repoRoot.appendingPathComponent("examples/agents.json"))
        for agent in catalog.agents {
            #expect(ModelProfiles.standard.profile(for: agent) != nil, "\(agent.id)")
        }
        // examples/models.json loads, and says the same as the built-in profiles.
        let example = try ModelProfiles.load(from: TestSupport.repoRoot.appendingPathComponent("examples/models.json"))
        #expect(example == .standard)
    }

    @Test func creditsAreConvertedWithTheConfigurableRate() throws {
        let kiro = ModelProfile(label: "K", levels: [:], inputCost: 100, outputCost: 100, unit: .credits)
        #expect(ModelProfiles(profiles: [:], creditPriceUSD: 0.02).unitCost(kiro) == 2)
        #expect(ModelProfiles(profiles: [:], creditPriceUSD: 0.04).unitCost(kiro) == 4)
        // Dollars are not converted; the mix is 80% input.
        let usd = ModelProfile(label: "U", levels: [:], inputCost: 10, outputCost: 20)
        #expect(abs(ModelProfiles.standard.unitCost(usd) - 12) < 0.0001)
        // Kiro · Sonnet costs less than Kiro · Opus and more than Kiro · Haiku.
        let s = ModelProfiles.standard
        let cost = { (id: String) in s.unitCost(s.profiles[id]!) }
        #expect(cost("kiro-haiku") < cost("kiro-sonnet") && cost("kiro-sonnet") < cost("kiro-opus"))
        #expect(abs(cost("claude-sonnet") * 5 - cost("claude-opus")) < 0.0001)
    }

    @Test func agentsWithoutAnEntryUseTheProfileTheirModelNames() {
        let s = ModelProfiles.standard
        #expect(s.profile(for: Self.agent("my-claude", "claude", model: "opus"))?.label == "Opus")
        #expect(s.profile(for: Self.agent("my-claude", "claude", model: "opus"))?.unit == .usd)
        // On kiro-cli the Kiro profile, in credits.
        #expect(s.profile(for: Self.agent("work-kiro", "/usr/local/bin/kiro-cli", model: "claude-sonnet-5"))?.unit == .credits)
        #expect(s.profile(for: Self.agent("agy-fast", "agy", model: "gemini-3.8-flash-medium"))?.label == "Gemini Flash")
        #expect(s.profile(for: Self.agent("big", "agy", model: "gemini-3.1-pro-high"))?.label == "Gemini Pro")
        #expect(s.profile(for: Self.agent("other", "aider")) == nil)
        #expect(ModelProfiles.none.profile(for: Self.agent("claude-opus", "claude", model: "opus")) == nil)
    }

    @Test func fileIsMergedOverTheDefaultsAndValidated() throws {
        let dir = try TempDir()
        let url = dir.file("models.json")
        #expect(try ModelProfiles.load(from: url) == .standard)

        try Data(#"""
        {"creditPriceUSD": 0.05,
         "profiles": {
           "kiro-opus": {"inputCost": 90},
           "claude-sonnet": {"levels": {"tests": 3}},
           "local": {"label": "Local", "levels": {"code": 2}, "inputCost": 0.1, "outputCost": 0.2, "speed": 4}
         }}
        """#.utf8).write(to: url)
        let loaded = try ModelProfiles.load(from: url)
        #expect(loaded.creditPriceUSD == 0.05)
        #expect(loaded.profiles["kiro-opus"]?.inputCost == 90)
        #expect(loaded.profiles["kiro-opus"]?.outputCost == ModelProfiles.standard.profiles["kiro-opus"]?.outputCost)
        #expect(loaded.profiles["kiro-opus"]?.levels == ModelProfiles.standard.profiles["kiro-opus"]?.levels)
        #expect(loaded.profiles["claude-sonnet"]?.level(for: .tests) == 3)
        #expect(loaded.profiles["claude-sonnet"]?.level(for: .code) == 3)
        // A new id: missing kinds count as 1.
        #expect(loaded.profiles["local"]?.level(for: .code) == 2)
        #expect(loaded.profiles["local"]?.level(for: .ui) == 1)
        #expect(loaded.profiles["gemini-pro"] == ModelProfiles.standard.profiles["gemini-pro"])

        try Data(#"{"profiles": {"new": {"levels": {"code": 4}}}}"#.utf8).write(to: url)
        #expect(throws: ConfigError.invalid(path: url.path, problems: [
            "profiles.new: inputCost is missing or negative.",
            "profiles.new: outputCost is missing or negative.",
            "profiles.new: level 4 for code is not 1, 2 or 3.",
        ])) { try ModelProfiles.load(from: url) }
        try Data(#"{"profiles": {"x": {"levels": {"cooking": 2}, "inputCost": 1, "outputCost": 1}}}"#.utf8).write(to: url)
        #expect(throws: ConfigError.self) { try ModelProfiles.load(from: url) }
        try Data("{".utf8).write(to: url)
        #expect(throws: ConfigError.self) { try ModelProfiles.load(from: url) }
    }

    @Test func standardPolicyWithProfilesRoutesTheExampleAgentsSensibly() throws {
        let catalog = try AgentCatalog.load(from: TestSupport.repoRoot.appendingPathComponent("examples/agents.json"))
        let router = Router(policy: .standard, catalog: catalog, profiles: .standard)
        let s = ModelProfiles.standard
        for kind in TaskKind.allCases {
            for complexity in 1...3 {
                let decision = router.route(ScoreTask(id: "t", title: "t", kind: kind, complexity: complexity))
                let executor = try #require(decision.executor)
                // Writers only, strong enough, never the read-only claude or codex entries.
                #expect(!executor.hasPrefix("claude") && executor != "codex")
                let agent = try #require(catalog.agents.first { $0.id == executor })
                #expect((s.profile(for: agent)?.level(for: kind) ?? 0) >= complexity, "\(kind) \(complexity) -> \(executor)")
                #expect(decision.reason.choice?.belowLevel == false)
                let reviewer = try #require(decision.reviewer)
                #expect(reviewer != executor)
                #expect(decision.reason.reviewerOtherFamily)
                let reviewerAgent = try #require(catalog.agents.first { $0.id == reviewer })
                #expect((s.profile(for: reviewerAgent)?.level(for: kind) ?? 0) >= complexity, "reviewer \(kind) \(complexity) -> \(reviewer)")
            }
        }
        // Small docs go to a small model; hard UI to one that does UI at level 3.
        #expect(router.route(ScoreTask(id: "t", title: "t", kind: .docs, complexity: 1)).executor == "kiro-haiku")
        #expect(router.route(ScoreTask(id: "t", title: "t", kind: .ui, complexity: 3)).executor == "kiro-sonnet")
        // Hard refactors need level 3: Gemini Pro and Kiro Opus. With the estimate (agents read far more
        // than they write) Gemini Pro's input price wins; the 80/20 mix of step 8 gave Kiro Opus.
        let refactor = ScoreTask(id: "t", title: "t", kind: .refactor, complexity: 3)
        #expect(router.route(refactor).executor == "gemini-pro")
        let estimator = router.estimator
        let gemini = try #require(estimator.cost(agentId: "gemini-pro", role: .executor, kind: .refactor, complexity: 3))
        let opus = try #require(estimator.cost(agentId: "kiro-opus", role: .executor, kind: .refactor, complexity: 3))
        #expect(gemini < opus)
    }

    @Test func maestroPromptHasTheComplexityScaleAndTheSplitRules() {
        let prompt = MaestroPrompts.plan(
            request: "r", workingDirectory: "/p", context: ProjectContext(files: [], omittedFiles: 0, documents: []), agents: []
        )
        #expect(prompt.contains("fewest tasks that still run well in parallel"))
        #expect(prompt.contains("self-contained"))
        #expect(prompt.contains("List in files the files it will touch"))
        #expect(prompt.contains("1 = mechanical and local"))
        #expect(prompt.contains("2 = logic in a few files"))
        #expect(prompt.contains("3 = design, a decision, or a change spread across the project"))
        #expect(prompt.contains("fixed cost of an agent"))
    }
}
