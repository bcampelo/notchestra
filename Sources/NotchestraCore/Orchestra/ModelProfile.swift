/// What the router knows about one agent (or model variant) of agents.json: how well it does each
/// kind of task, what it costs and how fast it is. Lives in `models.json` (`ModelProfiles`).
public struct ModelProfile: Codable, Sendable, Equatable {
    /// Unit of `inputCost` and `outputCost`.
    public enum CostUnit: String, Codable, Sendable {
        /// Dollars per million tokens.
        case usd
        /// Credits per million tokens (Kiro), converted with `ModelProfiles.creditPriceUSD`.
        case credits
    }

    /// Short name for the reason text ("Sonnet", "Gemini Pro").
    public var label: String
    /// Capability from 1 to 3 for each kind of task. A kind that is missing counts as 1.
    public var levels: [TaskKind: Int]
    /// Cost per million input and output tokens, in `unit`.
    public var inputCost: Double
    public var outputCost: Double
    public var unit: CostUnit
    /// Relative speed, higher is faster. Only breaks ties.
    public var speed: Double

    public init(
        label: String, levels: [TaskKind: Int], inputCost: Double, outputCost: Double,
        unit: CostUnit = .usd, speed: Double = 1
    ) {
        self.label = label
        self.levels = levels
        self.inputCost = inputCost
        self.outputCost = outputCost
        self.unit = unit
        self.speed = speed
    }

    /// Same level for every kind, except `overrides`.
    public static func levels(_ level: Int, _ overrides: [TaskKind: Int] = [:]) -> [TaskKind: Int] {
        var levels = Dictionary(uniqueKeysWithValues: TaskKind.allCases.map { ($0, level) })
        for (kind, value) in overrides { levels[kind] = value }
        return levels
    }

    public func level(for kind: TaskKind) -> Int {
        levels[kind] ?? 1
    }

    /// Share of input tokens in an agent task. Agents read much more than they write (files,
    /// tool results, the conversation again on every turn). The router compares the estimated cost
    /// of each task instead (`CostEstimator`); this mix stays for a quick price per million.
    public static let inputShare = 0.8

    /// Dollars per million tokens of a typical task mix, so profiles in credits and in dollars compare.
    public func unitCost(creditPriceUSD: Double) -> Double {
        let mixed = inputCost * Self.inputShare + outputCost * (1 - Self.inputShare)
        return unit == .credits ? mixed * creditPriceUSD : mixed
    }

    // MARK: Codable

    private enum CodingKeys: String, CodingKey { case label, levels, inputCost, outputCost, unit, speed }

    /// Every key is optional: a missing one comes from `base` (the built-in profile of the same id),
    /// so a models.json entry with only `inputCost` works. Without a base, `ModelProfiles.problems`
    /// reports what is missing.
    init(from decoder: any Decoder, base: ModelProfile?) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        label = try c.decodeIfPresent(String.self, forKey: .label) ?? base?.label ?? ""
        if let raw = try c.decodeIfPresent([String: Int].self, forKey: .levels) {
            var levels = base?.levels ?? [:]
            for (key, value) in raw {
                guard let kind = TaskKind(rawValue: key) else {
                    throw DecodingError.dataCorruptedError(
                        forKey: .levels, in: c, debugDescription: "Unknown task kind '\(key)' in levels."
                    )
                }
                levels[kind] = value
            }
            self.levels = levels
        } else {
            levels = base?.levels ?? [:]
        }
        inputCost = try c.decodeIfPresent(Double.self, forKey: .inputCost) ?? base?.inputCost ?? -1
        outputCost = try c.decodeIfPresent(Double.self, forKey: .outputCost) ?? base?.outputCost ?? -1
        unit = try c.decodeIfPresent(CostUnit.self, forKey: .unit) ?? base?.unit ?? .usd
        speed = try c.decodeIfPresent(Double.self, forKey: .speed) ?? base?.speed ?? 1
    }

    public init(from decoder: any Decoder) throws {
        try self.init(from: decoder, base: nil)
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(label, forKey: .label)
        let ordered = Dictionary(uniqueKeysWithValues: levels.map { ($0.key.rawValue, $0.value) })
        try c.encode(ordered, forKey: .levels)
        try c.encode(inputCost, forKey: .inputCost)
        try c.encode(outputCost, forKey: .outputCost)
        try c.encode(unit, forKey: .unit)
        try c.encode(speed, forKey: .speed)
    }

    /// Problems of a profile read from models.json, prefixed with its id.
    func problems(id: String) -> [String] {
        var problems: [String] = []
        if inputCost < 0 { problems.append("profiles.\(id): inputCost is missing or negative.") }
        if outputCost < 0 { problems.append("profiles.\(id): outputCost is missing or negative.") }
        if speed <= 0 { problems.append("profiles.\(id): speed must be above 0.") }
        for kind in TaskKind.allCases {
            if let value = levels[kind], !(1...3).contains(value) {
                problems.append("profiles.\(id): level \(value) for \(kind.rawValue) is not 1, 2 or 3.")
            }
        }
        return problems
    }
}
