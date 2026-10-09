import Foundation
import Testing
@testable import NotchestraCore

@Suite struct AgentChannelTests {
    private func agent(_ id: String, _ executable: String, family: String? = nil, color: String? = nil) -> AgentDefinition {
        AgentDefinition(id: id, name: id, executable: executable, arguments: ["{prompt}"], timeoutSeconds: 1, family: family, color: color)
    }

    @Test func parsesHexWithOrWithoutHash() {
        #expect(AgentChannel(hexString: "#12AB9f")?.hex == 0x12AB9F)
        #expect(AgentChannel(hexString: " 12ab9f ")?.hexString == "#12AB9F")
        #expect(AgentChannel(hexString: "#0000FF")?.hexString == "#0000FF")
        for invalid in ["", "#", "#12AB9", "#12AB9F00", "red", "#GG0000", "# 12AB9F"] {
            #expect(AgentChannel(hexString: invalid) == nil, "\(invalid)")
        }
    }

    @Test func masterColorsKeepTheirLightText() {
        #expect(AgentChannel.kiro.lightText == 0x5B48D6)
        #expect(AgentChannel.claude.lightText == 0xB84A28)
        #expect(AgentChannel.gemini.lightText == 0x1F6FD6)
        #expect(AgentChannel.codex.lightText == 0x14855E)
        #expect(AgentChannel.accent.lightText == 0xA35F00)
        // Typing a MASTER color gives the MASTER channel, light text included.
        #expect(AgentChannel(hexString: "#e8795a") == .claude)
    }

    @Test func customColorsGetADarkerLightText() {
        let channel = AgentChannel(hex: 0xC8_64_32)
        #expect(channel.lightText == 0x8C_46_23)
    }

    @Test func colorInAgentsJSONWins() {
        #expect(AgentChannel.of(agent("claude", "claude", color: "#123456")).hex == 0x123456)
        // Invalid or empty colors fall back to the default.
        #expect(AgentChannel.of(agent("claude", "claude", color: "laranja")) == .claude)
        #expect(AgentChannel.of(agent("claude", "claude", color: "")) == .claude)
        #expect(AgentChannel.defaultOf(agent("claude", "claude", color: "#123456")) == .claude)
    }

    @Test func defaultsComeFromExecutableIdOrFamily() {
        #expect(AgentChannel.of(agent("mine", "/opt/homebrew/bin/kiro-cli")) == .kiro)
        #expect(AgentChannel.of(agent("rev", "agy")) == .gemini)
        #expect(AgentChannel.of(agent("codex-mini", "my-wrapper")) == .codex)
        #expect(AgentChannel.of(agent("wrapper", "run-model", family: "anthropic")) == .claude)
        #expect(AgentChannel.of(agent("wrapper", "run-model", family: " Google ")) == .gemini)
        #expect(AgentChannel.of(agent("wrapper", "run-model", family: "openai")) == .codex)
        #expect(AgentChannel.of(agent("aider", "aider")) == .accent)
    }

    @Test func catalogLookupUsesTheAgentColor() {
        let catalog = AgentCatalog(agents: [agent("fast", "my-cli", color: "#00FF00"), agent("kiro", "kiro-cli")])
        #expect(AgentChannel.of(agentId: "fast", in: catalog).hex == 0x00FF00)
        #expect(AgentChannel.of(agentId: "kiro", in: catalog) == .kiro)
        #expect(AgentChannel.of(agentId: "claude-opus", in: catalog) == .claude)
        #expect(AgentChannel.of(agentId: "claude", in: nil) == .claude)
    }

    @Test func colorIsReadFromAndWrittenToJSON() throws {
        let json = ##"{"id":"k","name":"K","executable":"kiro-cli","arguments":["{prompt}"],"output":{"format":"text"},"timeoutSeconds":5,"color":"#AA00BB"}"##
        let decoded = try JSONDecoder().decode(AgentDefinition.self, from: Data(json.utf8))
        #expect(decoded.color == "#AA00BB")
        let plain = agent("k", "kiro-cli")
        let encoded = String(decoding: try JSONEncoder().encode(plain), as: UTF8.self)
        #expect(!encoded.contains("color"))
    }
}
