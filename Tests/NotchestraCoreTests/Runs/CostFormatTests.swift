import Testing
@testable import NotchestraCore

@Suite struct CostFormatTests {
    @Test func dollars() {
        #expect(CostFormat.usd(0.4249) == "$0.42")
        #expect(CostFormat.usd(12.5, .portuguese) == "US$ 12,50")
        #expect(CostFormat.usd(0) == "$0.00")
        #expect(CostFormat.usd(0.001) == "< $0.01")
        #expect(CostFormat.estimate(1.234) == "≈ $1.23")
        #expect(CostFormat.estimate(nil, .portuguese) == "sem preço")
    }

    @Test func tokens() {
        #expect(CostFormat.tokens(850) == "850")
        #expect(CostFormat.tokens(41_304) == "41.3k")
        #expect(CostFormat.tokens(41_304, .portuguese) == "41,3k")
        #expect(CostFormat.tokens(250_000) == "250k")
        #expect(CostFormat.tokens(1_234_567) == "1.2M")
    }

    @Test func callsAndTotals() {
        let measured = AgentCall(agentId: "c", role: .reviewer, round: 1, usage: TokenUsage(inputTokens: 41_304, outputTokens: 4), costUSD: 0.13, costSource: .reported)
        let unmeasured = AgentCall(agentId: "k", role: .executor, round: 1, usage: nil)
        let unpriced = AgentCall(agentId: "x", role: .executor, round: 1, usage: TokenUsage(inputTokens: 1_000, outputTokens: 500))
        #expect(CostFormat.call(measured) == "41.3k in · 4 out · $0.13")
        #expect(CostFormat.call(unmeasured) == "not measured")
        #expect(CostFormat.real(CallTotals([unmeasured])) == "not measured")
        #expect(CostFormat.real(CallTotals([unmeasured]), .portuguese) == "não medido")
        #expect(CostFormat.real(CallTotals([measured])) == "$0.13")
        #expect(CostFormat.real(CallTotals([measured, unmeasured])) == "$0.13 + 1 not measured")
        #expect(CostFormat.real(CallTotals([measured, unmeasured, unmeasured]), .portuguese) == "US$ 0,13 + 2 não medidas")
        #expect(CostFormat.real(CallTotals([unpriced])) == "1.5k tokens, no price")
    }
}
