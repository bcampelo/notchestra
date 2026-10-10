import Foundation
import Testing
@testable import NotchestraCore

@Suite struct AgentLabelTests {
    private func agent(_ id: String, _ name: String, model: String? = nil) -> AgentDefinition {
        AgentDefinition(id: id, name: name, executable: "x", arguments: [], timeoutSeconds: 60, model: model)
    }

    @Test func variantsKeepTheirName() {
        #expect(AgentLabel.text(agent("kiro-sonnet", "Kiro · Sonnet", model: "claude-sonnet-5")) == "Kiro · Sonnet")
        #expect(AgentLabel.text(agent("claude-opus", "Claude · Opus", model: "opus")) == "Claude · Opus")
    }

    @Test func aOneWordModelIsAppended() {
        #expect(AgentLabel.text(agent("kiro", "Kiro", model: "auto")) == "Kiro · Auto")
        #expect(AgentLabel.text(agent("c", "Claude", model: "opus")) == "Claude · Opus")
    }

    @Test func longOrRepeatedModelsAreLeftOut() {
        #expect(AgentLabel.text(agent("k", "Kiro", model: "claude-sonnet-5")) == "Kiro")
        #expect(AgentLabel.text(agent("g", "Gemini", model: "gemini")) == "Gemini")
        #expect(AgentLabel.text(agent("c", "Claude Code")) == "Claude Code")
        #expect(AgentLabel.text(agent("c", "Claude Code", model: " ")) == "Claude Code")
    }

    @Test func unknownOrBlankFallsBackToTheId() {
        let catalog = AgentCatalog(agents: [agent("kiro", "Kiro", model: "auto"), agent("blank", "  ")])
        #expect(AgentLabel.text(agentId: "kiro", catalog: catalog) == "Kiro · Auto")
        #expect(AgentLabel.text(agentId: "blank", catalog: catalog) == "blank")
        #expect(AgentLabel.text(agentId: "nope", catalog: catalog) == "nope")
        #expect(AgentLabel.text(agentId: "kiro", catalog: nil) == "kiro")
    }
}
