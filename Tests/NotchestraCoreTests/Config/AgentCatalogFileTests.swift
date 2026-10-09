import Foundation
import Testing
@testable import NotchestraCore

@Suite struct AgentCatalogFileTests {
    private func write(_ json: String, in tmp: TempDir) throws -> URL {
        let url = tmp.file("agents.json")
        try json.write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    private let original = """
    {
      "comment": "my agents",
      "agents": [
        {"id": "kiro", "name": "Kiro", "executable": "kiro-cli", "arguments": ["chat", "{prompt}"],
         "output": {"format": "text"}, "timeoutSeconds": 1800, "icon": "k.png"},
        {"id": "claude", "name": "Claude", "executable": "claude", "arguments": ["-p", "{prompt}"],
         "output": {"format": "json", "textPath": "result", "errorPath": "is_error"}, "timeoutSeconds": 900,
         "environment": {"A": "1"}}
      ]
    }
    """

    @Test func replacesOnlyTheEditedAgentAndKeepsUnknownKeys() throws {
        let tmp = try TempDir()
        let url = try write(original, in: tmp)
        var draft = AgentDraft(try AgentCatalog.load(from: url).agent(id: "kiro"))
        draft.name = "Kiro CLI"
        draft.timeoutText = "600"
        draft.outputFormat = .json
        draft.textPath = "text"
        let edited = try #require(draft.makeDefinition())

        let saved = try AgentCatalogFile.save(edited, to: url)
        #expect(try saved.agent(id: "kiro") == edited)
        #expect(try AgentCatalog.load(from: url) == saved)

        let raw = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        #expect(raw["comment"] as? String == "my agents")
        let agents = try #require(raw["agents"] as? [[String: Any]])
        #expect(agents.map { $0["id"] as? String } == ["kiro", "claude"])
        #expect(agents[0]["icon"] as? String == "k.png")
        #expect(try saved.agent(id: "claude").environment == ["A": "1"])
    }

    @Test func savesAndRemovesTheChannelColor() throws {
        let tmp = try TempDir()
        let url = try write(original, in: tmp)
        var draft = AgentDraft(try AgentCatalog.load(from: url).agent(id: "kiro"))
        draft.colorText = "#12AB9F"
        try AgentCatalogFile.save(try #require(draft.makeDefinition()), to: url)
        let kiro = try AgentCatalog.load(from: url).agent(id: "kiro")
        #expect(kiro.color == "#12AB9F")
        #expect(AgentChannel.of(kiro).hex == 0x12AB9F)

        draft = AgentDraft(kiro)
        draft.colorText = ""
        try AgentCatalogFile.save(try #require(draft.makeDefinition()), to: url)
        let raw = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        #expect((raw["agents"] as? [[String: Any]])?[0]["color"] == nil)
        #expect(AgentChannel.of(try AgentCatalog.load(from: url).agent(id: "kiro")) == .kiro)
    }

    @Test func removedOptionalKeysLeaveTheFile() throws {
        let tmp = try TempDir()
        let url = try write(original, in: tmp)
        var draft = AgentDraft(try AgentCatalog.load(from: url).agent(id: "claude"))
        draft.environmentText = ""
        draft.errorPath = ""
        try AgentCatalogFile.save(try #require(draft.makeDefinition()), to: url)

        let raw = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        let claude = try #require((raw["agents"] as? [[String: Any]])?[1])
        #expect(claude["environment"] == nil)
        #expect((claude["output"] as? [String: Any])?["errorPath"] == nil)
        #expect(try AgentCatalog.load(from: url).agent(id: "claude").output == .json(textPath: "result"))
    }

    @Test func keepsChangesMadeInTheFileMeanwhile() throws {
        let tmp = try TempDir()
        let url = try write(original, in: tmp)
        let kiro = try AgentCatalog.load(from: url).agent(id: "kiro")
        // Edited in a text editor after the page loaded.
        try write(original.replacingOccurrences(of: "\"name\": \"Claude\"", with: "\"name\": \"Claude Sonnet\""), in: tmp)

        var draft = AgentDraft(kiro)
        draft.name = "Kiro 2"
        let saved = try AgentCatalogFile.save(try #require(draft.makeDefinition()), to: url)
        #expect(try saved.agent(id: "claude").name == "Claude Sonnet")
        #expect(try saved.agent(id: "kiro").name == "Kiro 2")
    }

    @Test func agentRemovedFromTheFileIsAnError() throws {
        let tmp = try TempDir()
        let url = try write(original, in: tmp)
        let ghost = AgentDefinition(id: "codex", name: "Codex", executable: "codex", arguments: ["{prompt}"], timeoutSeconds: 1)
        #expect(throws: ConfigError.unknownAgent("codex", available: ["kiro", "claude"])) {
            try AgentCatalogFile.save(ghost, to: url)
        }
    }

    @Test func invalidResultIsNotWritten() throws {
        let tmp = try TempDir()
        let url = try write(original, in: tmp)
        let broken = AgentDefinition(id: "kiro", name: "Kiro", executable: "kiro-cli", arguments: ["chat"], timeoutSeconds: 1)
        #expect {
            try AgentCatalogFile.save(broken, to: url)
        } throws: { error in
            guard case .invalid(_, let problems) = error as? ConfigError else { return false }
            return problems == ["Agent 'kiro': arguments must contain {prompt}."]
        }
        #expect(try String(contentsOf: url, encoding: .utf8) == original)
    }

    @Test func fileThatIsNotACatalogIsAnError() throws {
        let tmp = try TempDir()
        let url = try write("[1, 2]", in: tmp)
        let agent = AgentDefinition(id: "kiro", name: "Kiro", executable: "kiro-cli", arguments: ["{prompt}"], timeoutSeconds: 1)
        #expect {
            try AgentCatalogFile.save(agent, to: url)
        } throws: { error in
            if case .invalidJSON = error as? ConfigError { return true }
            return false
        }
    }

    @Test func savedFileStaysReadableAndPretty() throws {
        let tmp = try TempDir()
        let url = try write(original, in: tmp)
        let kiro = try AgentCatalog.load(from: url).agent(id: "kiro")
        try AgentCatalogFile.save(kiro, to: url)
        let text = try String(contentsOf: url, encoding: .utf8)
        #expect(text.contains("\n    {\n"))
        #expect(text.hasSuffix("}\n"))
        #expect(!text.contains("\\/"))
    }
}
