/// Channel color of an agent (docs/design/MASTER.md, "Canais"). Agents.json has no `color` yet
/// (Fase 3.4), so known agents are matched by id or executable and the rest use the accent.
public struct AgentChannel: Sendable, Equatable {
    /// sRGB, 0...255.
    public let red: Int
    public let green: Int
    public let blue: Int

    public init(hex: UInt32) {
        red = Int((hex >> 16) & 0xff)
        green = Int((hex >> 8) & 0xff)
        blue = Int(hex & 0xff)
    }

    public static let kiro = AgentChannel(hex: 0x8B7CF6)
    public static let claude = AgentChannel(hex: 0xE8795A)
    public static let gemini = AgentChannel(hex: 0x4C9AFF)
    public static let codex = AgentChannel(hex: 0x3CCB9A)
    public static let accent = AgentChannel(hex: 0xF5A524)

    public static func of(agentId: String, executable: String? = nil) -> AgentChannel {
        let keys = [agentId.lowercased(), (executable ?? "").lowercased()]
        for key in keys where !key.isEmpty {
            if key.hasPrefix("kiro") { return .kiro }
            if key.hasPrefix("claude") { return .claude }
            if key.hasPrefix("gemini") || key == "agy" { return .gemini }
            if key.hasPrefix("codex") { return .codex }
        }
        return .accent
    }
}
