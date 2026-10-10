import Foundation

/// Model profiles by agent id, from `models.json` in Application Support (editable by the user,
/// example in `examples/models.json`). Without the file, the built-in `standard` profiles.
///
/// Entries of the file are merged over the built-in profile of the same id, key by key, so an
/// entry with only `inputCost` keeps the levels. An agent without its own entry gets the built-in
/// profile its `model` (or id) names: an agent `my-claude` with `"model": "opus"` counts as Opus.
public struct ModelProfiles: Sendable, Equatable {
    public var profiles: [String: ModelProfile]
    /// Dollars per credit, for the profiles in credits (Kiro).
    public var creditPriceUSD: Double

    public init(profiles: [String: ModelProfile], creditPriceUSD: Double = Self.standardCreditPriceUSD) {
        self.profiles = profiles
        self.creditPriceUSD = creditPriceUSD
    }

    /// No profiles: the router keeps the routing.json order, as before the profiles existed.
    public static let none = ModelProfiles(profiles: [:])

    /// Price of one Kiro credit inside the paid plans (Pro: $20 for 1,000 credits). Overage costs
    /// about twice that. An estimate; edit `creditPriceUSD` in models.json.
    public static let standardCreditPriceUSD = 0.02

    // MARK: Built-in profiles

    private static let opus = ModelProfile(label: "Opus", levels: ModelProfile.levels(3), inputCost: 15, outputCost: 75, speed: 1)
    private static let sonnet = ModelProfile(
        label: "Sonnet", levels: ModelProfile.levels(2, [.code: 3, .ui: 3]), inputCost: 3, outputCost: 15, speed: 2
    )
    private static let haiku = ModelProfile(
        label: "Haiku", levels: ModelProfile.levels(1, [.docs: 2, .research: 2]), inputCost: 1, outputCost: 5, speed: 3
    )
    private static let geminiPro = ModelProfile(
        label: "Gemini Pro", levels: ModelProfile.levels(3), inputCost: 2, outputCost: 12, speed: 2
    )
    private static let geminiFlash = ModelProfile(
        label: "Gemini Flash", levels: ModelProfile.levels(1, [.docs: 2, .research: 2]), inputCost: 0.5, outputCost: 3, speed: 3
    )
    private static let codex = ModelProfile(
        label: "Codex", levels: ModelProfile.levels(2, [.code: 3, .refactor: 3, .tests: 3]), inputCost: 1.25, outputCost: 10, speed: 1.5
    )

    /// Kiro bills credits; a variant has the level of the model it uses. Credits per million tokens
    /// follow the Kiro multipliers (Auto 1x, Opus 2.2x, Sonnet 1.3x, Haiku 0.4x).
    private static func kiro(_ model: ModelProfile, label: String, credits: Double) -> ModelProfile {
        ModelProfile(
            label: label, levels: model.levels, inputCost: credits, outputCost: credits * 5,
            unit: .credits, speed: model.speed
        )
    }

    /// Sensible defaults for the agents of `examples/agents.json`. Prices are list prices per
    /// million tokens (estimates; edit models.json when they change).
    public static let standard = ModelProfiles(profiles: [
        "claude-opus": opus,
        "claude-sonnet": sonnet,
        "claude-haiku": haiku,
        // Claude Code without --model uses Sonnet.
        "claude": ModelProfile(label: "Claude", levels: sonnet.levels, inputCost: 3, outputCost: 15, speed: 2),
        "kiro-opus": kiro(opus, label: "Opus", credits: 110),
        "kiro-sonnet": kiro(sonnet, label: "Sonnet", credits: 65),
        "kiro-haiku": kiro(haiku, label: "Haiku", credits: 20),
        // Auto picks the model per request, so nothing above level 2 is promised.
        "kiro": ModelProfile(
            label: "Kiro Auto", levels: ModelProfile.levels(2), inputCost: 50, outputCost: 250, unit: .credits, speed: 2
        ),
        "gemini-pro": geminiPro,
        "gemini-flash": geminiFlash,
        // agy without --model uses its default Pro model.
        "gemini": ModelProfile(label: "Gemini", levels: geminiPro.levels, inputCost: 2, outputCost: 12, speed: 2),
        "codex": codex,
    ])

    // MARK: Lookup

    /// The profile of an agent: its own entry, then the one its model or id names (`opus`,
    /// `sonnet`, `haiku`, `flash`, `pro`, `codex`), as a Kiro profile when the agent runs kiro-cli.
    /// Nil when nothing matches; the router then keeps the routing.json order for it.
    public func profile(for agent: AgentDefinition) -> ModelProfile? {
        if let own = profiles[agent.id] { return own }
        let isKiro = (agent.executable.split(separator: "/").last.map(String.init) ?? agent.executable)
            .lowercased().hasPrefix("kiro")
        for key in [agent.model, agent.id].compactMap({ $0?.lowercased() }) {
            for (word, claude, kiro) in Self.keywords where key.contains(word) {
                if let found = profiles[isKiro ? (kiro ?? claude) : claude] { return found }
            }
        }
        return nil
    }

    /// Model words and the built-in ids they map to (Kiro variant when there is one).
    private static let keywords: [(String, String, String?)] = [
        ("opus", "claude-opus", "kiro-opus"),
        ("sonnet", "claude-sonnet", "kiro-sonnet"),
        ("haiku", "claude-haiku", "kiro-haiku"),
        ("flash", "gemini-flash", nil),
        ("pro", "gemini-pro", nil),
        ("codex", "codex", nil),
        ("gpt", "codex", nil),
    ]

    /// Dollars per million tokens of a typical task, comparable across profiles.
    public func unitCost(_ profile: ModelProfile) -> Double {
        profile.unitCost(creditPriceUSD: creditPriceUSD)
    }

    /// Dollars of `input` (effective input tokens, see `TokenUsage.effectiveInputTokens`) and
    /// `output` tokens at the profile's prices, credits converted with `creditPriceUSD`.
    public func cost(_ profile: ModelProfile, input: Double, output: Double) -> Double {
        let amount = (input * profile.inputCost + output * profile.outputCost) / 1_000_000
        return profile.unit == .credits ? amount * creditPriceUSD : amount
    }

    // MARK: Validation

    public var problems: [String] {
        var problems: [String] = []
        if creditPriceUSD < 0 { problems.append("creditPriceUSD must not be negative.") }
        for (id, profile) in profiles.sorted(by: { $0.key < $1.key }) {
            problems += profile.problems(id: id)
        }
        return problems
    }

    // MARK: Disk

    public static var defaultURL: URL {
        NotchestraPaths.applicationSupport.appendingPathComponent("models.json")
    }

    /// The built-in profiles when the file does not exist; an error when it exists but is broken,
    /// so the user's edits are not silently ignored.
    public static func load(from url: URL = defaultURL) throws(ConfigError) -> ModelProfiles {
        guard FileManager.default.fileExists(atPath: url.path) else { return .standard }
        let data = try ConfigFile.read(url)
        let file: File = try ConfigFile.decode(data, path: url.path)
        var loaded = standard
        loaded.creditPriceUSD = file.creditPriceUSD ?? standard.creditPriceUSD
        for (id, profile) in file.profiles { loaded.profiles[id] = profile }
        let problems = loaded.problems
        guard problems.isEmpty else { throw .invalid(path: url.path, problems: problems) }
        return loaded
    }

    /// The file format: `{"creditPriceUSD": 0.04, "profiles": {"kiro-opus": {...}}}`.
    private struct File: Decodable {
        let creditPriceUSD: Double?
        let profiles: [String: ModelProfile]

        private struct Key: CodingKey {
            let stringValue: String
            init(stringValue: String) { self.stringValue = stringValue }
            var intValue: Int? { nil }
            init?(intValue: Int) { nil }
        }

        private enum CodingKeys: String, CodingKey { case creditPriceUSD, profiles }

        init(from decoder: any Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            creditPriceUSD = try c.decodeIfPresent(Double.self, forKey: .creditPriceUSD)
            var profiles: [String: ModelProfile] = [:]
            if c.contains(.profiles) {
                let entries = try c.nestedContainer(keyedBy: Key.self, forKey: .profiles)
                for key in entries.allKeys {
                    let base = ModelProfiles.standard.profiles[key.stringValue]
                    profiles[key.stringValue] = try ModelProfile(from: entries.superDecoder(forKey: key), base: base)
                }
            }
            self.profiles = profiles
        }
    }
}

extension ModelProfiles: Encodable {
    private enum EncodingKeys: String, CodingKey { case creditPriceUSD, profiles }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: EncodingKeys.self)
        try c.encode(creditPriceUSD, forKey: .creditPriceUSD)
        try c.encode(profiles, forKey: .profiles)
    }
}
