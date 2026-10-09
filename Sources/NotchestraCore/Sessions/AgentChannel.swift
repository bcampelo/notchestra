/// Channel color of an agent (docs/design/MASTER.md, "Canais"). `color` in agents.json (hex) wins;
/// otherwise known agents get the MASTER color by executable, id or family, and the rest the accent.
public struct AgentChannel: Sendable, Equatable {
    /// sRGB, 0...255.
    public let red: Int
    public let green: Int
    public let blue: Int
    /// Darker variant for text on the light theme ("Texto no claro" in the MASTER).
    public let lightText: UInt32

    /// `lightText` defaults to the color darkened by `lightTextFactor`.
    public init(hex: UInt32, lightText: UInt32? = nil) {
        red = Int((hex >> 16) & 0xff)
        green = Int((hex >> 8) & 0xff)
        blue = Int(hex & 0xff)
        self.lightText = lightText ?? Self.darkened(hex)
    }

    /// `#8B7CF6` or `8b7cf6` (no alpha). Spaces around are ignored. A MASTER color keeps its
    /// MASTER light text.
    public init?(hexString: String) {
        guard let hex = Self.parseHex(hexString) else { return nil }
        if let known = (Self.defaults + [.accent]).first(where: { $0.hex == hex }) {
            self = known
        } else {
            self.init(hex: hex)
        }
    }

    public var hex: UInt32 { UInt32(red) << 16 | UInt32(green) << 8 | UInt32(blue) }

    /// `#8B7CF6`, the form written to agents.json.
    public var hexString: String { Self.format(hex) }

    public static let kiro = AgentChannel(hex: 0x8B7CF6, lightText: 0x5B48D6)
    public static let claude = AgentChannel(hex: 0xE8795A, lightText: 0xB84A28)
    public static let gemini = AgentChannel(hex: 0x4C9AFF, lightText: 0x1F6FD6)
    public static let codex = AgentChannel(hex: 0x3CCB9A, lightText: 0x14855E)
    /// Unknown agents. Same as the MASTER `accent`, with `accent.text.light` on the light theme.
    public static let accent = AgentChannel(hex: 0xF5A524, lightText: 0xA35F00)

    /// The four MASTER channels, in the order of the agents page palette.
    public static let defaults: [AgentChannel] = [.kiro, .claude, .gemini, .codex]

    /// Light text is the color times this factor, for custom colors.
    static let lightTextFactor = 0.7

    /// Default color by id or executable, then by family (`anthropic`, `google`, `openai`).
    public static func of(agentId: String, executable: String? = nil, family: String? = nil) -> AgentChannel {
        let keys = [agentId.lowercased(), executableName(executable ?? "")]
        for key in keys where !key.isEmpty {
            if key.hasPrefix("kiro") { return .kiro }
            if key.hasPrefix("claude") { return .claude }
            if key.hasPrefix("gemini") || key == "agy" { return .gemini }
            if key.hasPrefix("codex") { return .codex }
        }
        switch family?.trimmingCharacters(in: .whitespaces).lowercased() {
        case AgentFamily.anthropic: return .claude
        case AgentFamily.google: return .gemini
        case AgentFamily.openai: return .codex
        default: return .accent
        }
    }

    /// The agent's `color` when it is a valid hex, else the default of `of(agentId:executable:family:)`.
    public static func of(_ agent: AgentDefinition) -> AgentChannel {
        if let color = agent.color, let channel = AgentChannel(hexString: color) { return channel }
        return defaultOf(agent)
    }

    /// The MASTER color for this agent, ignoring its `color` (the "Padrão" of the agents page).
    public static func defaultOf(_ agent: AgentDefinition) -> AgentChannel {
        of(agentId: agent.id, executable: agent.executable, family: agent.family)
    }

    /// Channel of an agent id in a catalog. Ids not in the catalog use the defaults by id.
    public static func of(agentId: String, in catalog: AgentCatalog?) -> AgentChannel {
        if let agent = catalog?.agents.first(where: { $0.id == agentId }) { return of(agent) }
        return of(agentId: agentId)
    }

    // MARK: Helpers

    static func parseHex(_ text: String) -> UInt32? {
        var digits = Substring(text.trimmingCharacters(in: .whitespaces))
        if digits.hasPrefix("#") { digits = digits.dropFirst() }
        guard digits.count == 6, digits.allSatisfy(\.isHexDigit) else { return nil }
        return UInt32(digits, radix: 16)
    }

    static func format(_ hex: UInt32) -> String {
        let digits = String(hex, radix: 16, uppercase: true)
        return "#" + String(repeating: "0", count: max(0, 6 - digits.count)) + digits
    }

    private static func darkened(_ hex: UInt32) -> UInt32 {
        let parts = [(hex >> 16) & 0xff, (hex >> 8) & 0xff, hex & 0xff]
            .map { UInt32((Double($0) * lightTextFactor).rounded()) }
        return parts[0] << 16 | parts[1] << 8 | parts[2]
    }

    private static func executableName(_ executable: String) -> String {
        (executable.split(separator: "/").last.map(String.init) ?? executable).lowercased()
    }
}
