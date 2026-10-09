import Foundation
import Testing
@testable import NotchestraCore

@Suite struct AgentCatalogTests {
    @Test func loadsExampleAgents() throws {
        let catalog = try AgentCatalog.load(from: TestSupport.repoRoot.appendingPathComponent("examples/agents.json"))
        #expect(catalog.agents.first?.id == "kiro")
        for id in ["claude", "codex", "gemini"] { #expect((try? catalog.agent(id: id)) != nil) }
        let claude = try catalog.agent(id: "claude")
        #expect(claude.output == .streamJSON(textPath: "result", errorPath: "is_error", permissionDenialsPath: "permission_denials"))
        #expect(claude.arguments.contains("{prompt}"))
        #expect(try catalog.agent(id: "kiro").output == .text)
        #expect(try catalog.agent(id: "kiro").environment == ["PYTHONDONTWRITEBYTECODE": "1"])
    }

    /// Live output (docs/ORQUESTRA.md, "Saída ao vivo"): Claude and agy stream events; the Claude
    /// entries keep the tool rules of docs/decisoes/0008.
    @Test func claudeAndAgyExamplesStreamJSON() throws {
        let catalog = try AgentCatalog.load(from: TestSupport.repoRoot.appendingPathComponent("examples/agents.json"))
        for agent in catalog.agents where agent.executable == "claude" {
            let args = agent.arguments
            let format = try #require(args.firstIndex(of: "--output-format"), "\(agent.id)")
            #expect(args[format + 1] == "stream-json", "\(agent.id)")
            #expect(args.contains("--verbose"), "\(agent.id): -p with stream-json needs --verbose")
            #expect(args.firstIndex(of: "--allowedTools").map { args[$0 + 1] } == "Read,Grep,Glob,Bash", "\(agent.id)")
            #expect(args.firstIndex(of: "--disallowedTools").map { args[$0 + 1] } == "Edit,Write,NotebookEdit", "\(agent.id)")
            #expect(agent.output == .streamJSON(textPath: "result", errorPath: "is_error", permissionDenialsPath: "permission_denials"))
        }
        for agent in catalog.agents where agent.executable == "agy" {
            let format = try #require(agent.arguments.firstIndex(of: "--output-format"), "\(agent.id)")
            #expect(agent.arguments[format + 1] == "stream-json", "\(agent.id)")
            #expect(agent.arguments.contains("--dangerously-skip-permissions"), "\(agent.id)")
            #expect(agent.output == .streamJSON(textPath: "result.response", permissionDenialsPath: "result.denied_actions"))
        }
    }

    @Test func everyExampleAgentSkipsPythonBytecode() throws {
        let catalog = try AgentCatalog.load(from: TestSupport.repoRoot.appendingPathComponent("examples/agents.json"))
        for agent in catalog.agents {
            #expect(agent.environment?["PYTHONDONTWRITEBYTECODE"] == "1", "\(agent.id)")
            #expect(AgentEnvironmentSuggestion.missing(in: agent.environment).isEmpty, "\(agent.id)")
        }
    }

    @Test func exampleHasModelVariants() throws {
        let catalog = try AgentCatalog.load(from: TestSupport.repoRoot.appendingPathComponent("examples/agents.json"))
        let expected: [(String, String, String)] = [
            ("claude-opus", "opus", AgentFamily.anthropic),
            ("claude-sonnet", "sonnet", AgentFamily.anthropic),
            ("claude-haiku", "haiku", AgentFamily.anthropic),
            ("kiro-opus", "claude-opus-5", AgentFamily.anthropic),
            ("kiro-sonnet", "claude-sonnet-5", AgentFamily.anthropic),
            ("gemini-pro", "gemini-3.1-pro-high", AgentFamily.google),
            ("gemini-flash", "gemini-3.8-flash-medium", AgentFamily.google),
        ]
        for (id, model, family) in expected {
            let agent = try catalog.agent(id: id)
            #expect(agent.model == model)
            #expect(AgentFamily.of(agent) == family)
            let args = agent.arguments(withPrompt: "hi")
            let flag = try #require(args.firstIndex(of: "--model"))
            #expect(args[flag + 1] == model)
            #expect(agent.interactiveArguments?.suffix(2) == ["--model", model])
        }
        // Variants share the base entry's command.
        let claude = try catalog.agent(id: "claude"), opus = try catalog.agent(id: "claude-opus")
        #expect(opus.arguments.filter { $0 != "--model" && $0 != "opus" } == claude.arguments)
        #expect(opus.output == claude.output)
    }

    @Test func familyIsInferredFromTheExecutableWhenMissing() {
        func agent(_ id: String, _ executable: String, family: String? = nil) -> AgentDefinition {
            AgentDefinition(id: id, name: id, executable: executable, arguments: ["{prompt}"], timeoutSeconds: 1, family: family)
        }
        #expect(AgentFamily.of(agent("x", "/opt/bin/claude")) == AgentFamily.anthropic)
        #expect(AgentFamily.of(agent("x", "agy")) == AgentFamily.google)
        #expect(AgentFamily.of(agent("x", "codex")) == AgentFamily.openai)
        #expect(AgentFamily.of(agent("x", "kiro-cli")) == "kiro-cli")
        #expect(AgentFamily.of(agent("x", "kiro-cli", family: " Anthropic ")) == AgentFamily.anthropic)
    }

    @Test func modelAndFamilyAreOptionalAndSurviveTheEditor() throws {
        let json = #"{"agents": [{"id": "a", "name": "A", "executable": "a", "arguments": ["{prompt}"], "output": {"format": "text"}, "timeoutSeconds": 1, "model": "m", "family": "f"}]}"#
        let catalog = try JSONDecoder().decode(AgentCatalog.self, from: Data(json.utf8))
        #expect(catalog.agents[0].model == "m")
        #expect(catalog.agents[0].family == "f")
        var draft = AgentDraft(catalog.agents[0])
        draft.name = "B"
        #expect(draft.makeDefinition()?.model == "m")
        #expect(draft.makeDefinition()?.family == "f")
    }

    @Test func unknownAgentListsAvailableOnes() throws {
        let catalog = AgentCatalog(agents: [
            AgentDefinition(id: "a", name: "A", executable: "a", arguments: ["{prompt}"], timeoutSeconds: 1),
        ])
        #expect(throws: ConfigError.unknownAgent("b", available: ["a"])) { try catalog.agent(id: "b") }
    }

    @Test func roundTripsThroughJSON() throws {
        let catalog = AgentCatalog(agents: [
            AgentDefinition(
                id: "a", name: "A", executable: "a", arguments: ["{prompt}"],
                output: .json(textPath: "x.y", errorPath: "is_error"), timeoutSeconds: 3, environment: ["K": "V"]
            ),
        ])
        let data = try JSONEncoder().encode(catalog)
        #expect(try JSONDecoder().decode(AgentCatalog.self, from: data) == catalog)
    }

    @Test func reportsValidationProblems() throws {
        let tmp = try TempDir()
        let url = tmp.file("agents.json")
        try """
        {"agents": [
          {"id": "a", "name": "A", "executable": "a", "arguments": ["{prompt}"], "output": {"format": "text"}, "timeoutSeconds": 10},
          {"id": "a", "name": "A2", "executable": "", "arguments": ["no placeholder"], "output": {"format": "text"}, "timeoutSeconds": 0}
        ]}
        """.write(to: url, atomically: true, encoding: .utf8)

        #expect {
            try AgentCatalog.load(from: url)
        } throws: { error in
            guard case .invalid(_, let problems) = error as? ConfigError else { return false }
            return problems == [
                "Agent 'a': duplicated id.",
                "Agent 'a': executable is empty.",
                "Agent 'a': arguments must contain {prompt}.",
                "Agent 'a': timeoutSeconds must be greater than zero.",
            ]
        }
    }

    @Test func unknownOutputFormatIsInvalidJSON() throws {
        let tmp = try TempDir()
        let url = tmp.file("agents.json")
        try """
        {"agents": [{"id": "a", "name": "A", "executable": "a", "arguments": ["{prompt}"], "output": {"format": "xml"}, "timeoutSeconds": 1}]}
        """.write(to: url, atomically: true, encoding: .utf8)
        #expect {
            try AgentCatalog.load(from: url)
        } throws: { error in
            guard case .invalidJSON(_, let reason) = error as? ConfigError else { return false }
            return reason.contains("Unknown output format 'xml'")
        }
    }

    @Test func missingKeyIsReportedWithLocation() throws {
        let tmp = try TempDir()
        let url = tmp.file("agents.json")
        try #"{"agents": [{"id": "a", "name": "A", "arguments": [], "output": {"format": "text"}, "timeoutSeconds": 1}]}"#
            .write(to: url, atomically: true, encoding: .utf8)
        #expect {
            try AgentCatalog.load(from: url)
        } throws: { error in
            guard case .invalidJSON(_, let reason) = error as? ConfigError else { return false }
            return reason == "missing key 'executable' at agents.[0]"
        }
    }

    @Test func missingFileIsUnreadable() {
        #expect {
            try AgentCatalog.load(from: URL(fileURLWithPath: "/nonexistent/agents.json"))
        } throws: { error in
            if case .unreadable = error as? ConfigError { return true }
            return false
        }
    }
}

@Suite struct AgentCatalogInstallTests {
    private let example = TestSupport.repoRoot.appendingPathComponent("examples/agents.json")

    @Test func copiesTheExampleOnFirstUse() throws {
        let tmp = try TempDir()
        let destination = tmp.url.appendingPathComponent("Application Support/Notchestra/agents.json")
        #expect(try AgentCatalog.installDefaultIfNeeded(from: example, to: destination))
        #expect(try AgentCatalog.load(from: destination) == AgentCatalog.load(from: example))
    }

    @Test func neverOverwritesTheUserFile() throws {
        let tmp = try TempDir()
        let destination = tmp.file("agents.json")
        try "my agents".write(to: destination, atomically: true, encoding: .utf8)
        #expect(try AgentCatalog.installDefaultIfNeeded(from: example, to: destination) == false)
        #expect(try String(contentsOf: destination, encoding: .utf8) == "my agents")
    }

    @Test func missingExampleThrows() throws {
        let tmp = try TempDir()
        #expect(throws: (any Error).self) {
            try AgentCatalog.installDefaultIfNeeded(from: tmp.file("nope.json"), to: tmp.file("agents.json"))
        }
    }
}
