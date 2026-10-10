import Foundation

/// Dollars and tokens as text, in English for the CLI and in Portuguese for the app.
/// "não medido" never becomes a number.
public enum CostFormat {
    public enum Language: Sendable {
        case english, portuguese
    }

    /// "$0.42" or "US$ 0,42"; "< $0.01" for a positive amount that rounds to zero.
    public static func usd(_ value: Double, _ language: Language = .english) -> String {
        let prefix = language == .english ? "$" : "US$ "
        if value > 0 && value < 0.005 {
            return "< " + prefix + number(0.01, decimals: 2, language)
        }
        return prefix + number(value, decimals: 2, language)
    }

    /// "≈ $0.42": an estimate.
    public static func estimate(_ value: Double?, _ language: Language = .english) -> String {
        guard let value else { return language == .english ? "no price" : "sem preço" }
        return "≈ " + usd(value, language)
    }

    /// "850", "41.3k", "1.2M" ("41,3k" in Portuguese).
    public static func tokens(_ count: Double, _ language: Language = .english) -> String {
        let value = max(0, count)
        if value < 1_000 { return String(Int(value.rounded())) }
        if value < 1_000_000 {
            return number(value / 1_000, decimals: value < 100_000 ? 1 : 0, language) + "k"
        }
        return number(value / 1_000_000, decimals: 1, language) + "M"
    }

    public static func notMeasured(_ language: Language = .english) -> String {
        language == .english ? "not measured" : "não medido"
    }

    /// What one call used: "41.3k in · 120 out · $0.13" or "not measured".
    public static func call(_ call: AgentCall, _ language: Language = .english) -> String {
        guard let usage = call.usage else { return notMeasured(language) }
        var text = "\(tokens(Double(usage.inputTokens), language)) in · \(tokens(Double(usage.outputTokens), language)) out"
        if let cost = call.costUSD { text += " · " + usd(cost, language) }
        return text
    }

    /// The real cost of several calls: "$0.42", "$0.42 + 2 not measured", "41.3k tokens, no price"
    /// or "not measured".
    public static func real(_ totals: CallTotals, _ language: Language = .english) -> String {
        guard totals.isMeasured else { return notMeasured(language) }
        let english = language == .english
        var text: String
        if let cost = totals.costUSD {
            text = usd(cost, language)
        } else {
            let count = tokens(Double(totals.inputTokens + totals.outputTokens), language)
            text = english ? "\(count) tokens, no price" : "\(count) tokens, sem preço"
        }
        let missing = totals.unmeasuredCalls
        if missing > 0 {
            text += english ? " + \(missing) not measured" : " + \(missing) não \(missing == 1 ? "medida" : "medidas")"
        }
        return text
    }

    private static func number(_ value: Double, decimals: Int, _ language: Language) -> String {
        let text = String(format: "%.\(decimals)f", value)
        return language == .english ? text : text.replacingOccurrences(of: ".", with: ",")
    }
}
