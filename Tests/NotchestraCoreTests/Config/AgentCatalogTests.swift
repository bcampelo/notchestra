import Foundation
import Testing
@testable import NotchestraCore

@Suite struct AgentCatalogTests {
    @Test func loadsExampleAgents() throws {
        let catalog = try AgentCatalog.load(from: TestSupport.repoRoot.appendingPathComponent("examples/agents.json"))
        #expect(Array(catalog.agents.map(\.id).prefix(3)) == ["kiro", "claude", "codex"])
        let claude = try catalog.agent(id: "claude")
        #expect(claude.output == .json(textPath: "result", errorPath: "is_error", permissionDenialsPath: "permission_denials"))
        #expect(claude.arguments.contains("{prompt}"))
        #expect(try catalog.agent(id: "kiro").output == .text)
        #expect(try catalog.agent(id: "kiro").environment == nil)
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
