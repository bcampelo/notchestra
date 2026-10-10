import Foundation

/// Tokens (and, when the CLI says it, dollars) one agent call used, read from the final `result`
/// event of a `stream-json` agent or the JSON object of a `json` agent.
///
/// No vendor is special; the shapes the CLIs print today are recognized by their keys:
/// - `claude -p`: `usage` with `input_tokens`, `cache_creation_input_tokens`, `cache_read_input_tokens`
///   and `output_tokens` (the three input counts are separate), and `total_cost_usd`.
/// - `agy -p`: `result.usage` with `input_tokens` (cache reads included, since `total_tokens` is
///   input plus output), `cache_read_tokens` and `output_tokens`. No price.
///
/// Kiro and Codex print text, so their calls have no usage ("não medido"). Nothing is invented.
public struct TokenUsage: Codable, Sendable, Equatable {
    /// Every input token, cached ones included.
    public var inputTokens: Int
    /// Input tokens read from the prompt cache, which cost a fraction of a normal input token.
    public var cachedInputTokens: Int
    public var outputTokens: Int
    /// What the CLI said the call cost, in dollars (`total_cost_usd` of Claude).
    public var reportedCostUSD: Double?

    public init(inputTokens: Int, cachedInputTokens: Int = 0, outputTokens: Int, reportedCostUSD: Double? = nil) {
        self.inputTokens = inputTokens
        self.cachedInputTokens = min(max(cachedInputTokens, 0), max(inputTokens, 0))
        self.outputTokens = outputTokens
        self.reportedCostUSD = reportedCostUSD
    }

    /// Share of the input price a cached input token costs (Anthropic and Google bill cache reads
    /// at about 10%).
    public static let cachedInputPriceShare = 0.1

    /// Input tokens counted at the full input price: the uncached ones plus a tenth of the cached.
    /// What the estimates (`TokenEstimate.input`) and the profile prices work with.
    public var effectiveInputTokens: Double {
        Double(inputTokens - cachedInputTokens) + Double(cachedInputTokens) * Self.cachedInputPriceShare
    }

    public static func + (a: TokenUsage, b: TokenUsage) -> TokenUsage {
        let cost: Double? = switch (a.reportedCostUSD, b.reportedCostUSD) {
        case let (x?, y?): x + y
        case let (x?, nil): x
        case let (nil, y?): y
        case (nil, nil): nil
        }
        return TokenUsage(
            inputTokens: a.inputTokens + b.inputTokens, cachedInputTokens: a.cachedInputTokens + b.cachedInputTokens,
            outputTokens: a.outputTokens + b.outputTokens, reportedCostUSD: cost
        )
    }

    // MARK: Parsing

    /// Usage of a whole stdout: the last `result` event for `stream-json`, the JSON object for
    /// `json`. Nil for text agents and when the CLI printed no usage.
    public static func parse(output: String, spec: OutputSpec) -> TokenUsage? {
        switch spec {
        case .text:
            return nil
        case .json:
            guard let data = output.trimmingCharacters(in: .whitespacesAndNewlines).data(using: .utf8),
                  let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
            else { return nil }
            return from(resultEvent: object)
        case .streamJSON:
            return StreamJSONParser.resultEvent(in: output).flatMap(from(resultEvent:))
        }
    }

    /// Usage of one `result` event (or JSON answer). Looks for `usage` at the top and inside
    /// `result`; nil without token counts.
    public static func from(resultEvent event: [String: Any]) -> TokenUsage? {
        let nested = event["result"] as? [String: Any]
        let usage = event["usage"] as? [String: Any] ?? nested?["usage"] as? [String: Any]
        let cost = number(event["total_cost_usd"]) ?? number(nested?["total_cost_usd"])
            ?? number(event["cost_usd"]) ?? number(nested?["cost_usd"])
        guard let usage else { return nil }
        let base = int(usage["input_tokens"])
        let output = int(usage["output_tokens"])
        guard base != nil || output != nil else { return nil }
        let cacheWrite = int(usage["cache_creation_input_tokens"]) ?? 0
        let input: Int
        let cached: Int
        if let claudeCached = int(usage["cache_read_input_tokens"]) {
            // Anthropic counts the three kinds of input apart.
            input = (base ?? 0) + cacheWrite + claudeCached
            cached = claudeCached
        } else {
            // agy and others: cache reads are part of the input count.
            input = (base ?? 0) + cacheWrite
            cached = int(usage["cache_read_tokens"]) ?? int(usage["cached_input_tokens"]) ?? 0
        }
        return TokenUsage(inputTokens: input, cachedInputTokens: cached, outputTokens: output ?? 0, reportedCostUSD: cost)
    }

    private static func number(_ value: Any?) -> Double? {
        guard let value = value as? NSNumber, CFGetTypeID(value) != CFBooleanGetTypeID() else { return nil }
        let double = value.doubleValue
        return double.isFinite && double >= 0 ? double : nil
    }

    private static func int(_ value: Any?) -> Int? {
        number(value).map { Int($0.rounded()) }
    }
}
