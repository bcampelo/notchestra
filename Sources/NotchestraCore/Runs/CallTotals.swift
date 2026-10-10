import Foundation

/// Sum of several agent calls: how many were measured, the tokens and the dollars of the measured
/// ones. A total without any measured call is "não medido"; with some unmeasured calls it is partial.
public struct CallTotals: Codable, Sendable, Equatable {
    public var calls = 0
    public var measuredCalls = 0
    public var inputTokens = 0
    public var cachedInputTokens = 0
    public var outputTokens = 0
    /// Dollars of the measured calls that have a price. Nil when none has.
    public var costUSD: Double?
    /// Measured calls without a price (tokens of an agent without a profile).
    public var unpricedCalls = 0

    public init() {}

    public init(_ calls: [AgentCall]) {
        for call in calls { add(call) }
    }

    public mutating func add(_ call: AgentCall) {
        calls += 1
        guard let usage = call.usage else { return }
        measuredCalls += 1
        inputTokens += usage.inputTokens
        cachedInputTokens += usage.cachedInputTokens
        outputTokens += usage.outputTokens
        if let cost = call.costUSD {
            costUSD = (costUSD ?? 0) + cost
        } else {
            unpricedCalls += 1
        }
    }

    public static func + (a: CallTotals, b: CallTotals) -> CallTotals {
        var sum = a
        sum.calls += b.calls
        sum.measuredCalls += b.measuredCalls
        sum.inputTokens += b.inputTokens
        sum.cachedInputTokens += b.cachedInputTokens
        sum.outputTokens += b.outputTokens
        sum.unpricedCalls += b.unpricedCalls
        if let cost = b.costUSD { sum.costUSD = (sum.costUSD ?? 0) + cost }
        return sum
    }

    public var unmeasuredCalls: Int { calls - measuredCalls }
    /// At least one call was measured.
    public var isMeasured: Bool { measuredCalls > 0 }
    /// Some calls were measured and some were not: the dollars are a floor.
    public var isPartial: Bool { isMeasured && (unmeasuredCalls > 0 || unpricedCalls > 0) }

    /// Effective input tokens (cached ones at their share of the price), as in `TokenUsage`.
    public var effectiveInputTokens: Double {
        Double(inputTokens - cachedInputTokens) + Double(cachedInputTokens) * TokenUsage.cachedInputPriceShare
    }
}
