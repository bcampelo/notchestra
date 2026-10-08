import Foundation
import NotchestraCore

/// Portuguese text for limits: window names, reset times, age and problems.
enum UsageText {
    /// "5h", "7 dias", "Gemini Models · semana".
    static func shortName(_ window: UsageWindow) -> String {
        let span: String = switch window.span {
        case .fiveHours: "5h"
        case .day: "dia"
        case .week: "7 dias"
        case .month: "mês"
        case .unknown: "janela"
        }
        if window.id == "credits" { return "créditos do mês" }
        if let name = window.name, window.id != "spend_limit" { return "\(name) · \(span)" }
        if window.id == "spend_limit" { return "gasto (\(span))" }
        return span
    }

    /// "da janela de 5h", "da semana (Gemini Models)", "dos créditos do mês".
    static func phrase(_ window: UsageWindow) -> String {
        if window.id == "credits" { return "dos créditos do mês" }
        let base: String = switch window.span {
        case .fiveHours: "da janela de 5h"
        case .day: "da cota do dia"
        case .week: "da cota de 7 dias"
        case .month: "da cota do mês"
        case .unknown: "da cota"
        }
        if let name = window.name, window.id != "spend_limit" { return "\(base) (\(name))" }
        return base
    }

    /// "reseta às 23:40", "reseta amanhã às 9:00", "reseta em 15/10 às 13:14", "reseta em 1/11".
    /// Midnight counts as a date without time (Kiro only says the day).
    static func reset(_ date: Date?, now: Date, calendar: Calendar = .current) -> String? {
        guard let date else { return nil }
        if date <= now { return "já resetou" }
        let time = calendar.dateComponents([.hour, .minute], from: date)
        let hasTime = time.hour != 0 || time.minute != 0
        let clock = String(format: "%d:%02d", time.hour ?? 0, time.minute ?? 0)
        if calendar.isDate(date, inSameDayAs: now) { return "reseta às \(clock)" }
        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: now), calendar.isDate(date, inSameDayAs: tomorrow) {
            return hasTime ? "reseta amanhã às \(clock)" : "reseta amanhã"
        }
        let day = calendar.dateComponents([.day, .month], from: date)
        let dayText = "\(day.day ?? 0)/\(day.month ?? 0)"
        return hasTime ? "reseta em \(dayText) às \(clock)" : "reseta em \(dayText)"
    }

    /// "agora", "há 5 min", "há 2 h", "há 3 dias".
    static func age(_ date: Date, now: Date) -> String {
        let seconds = max(0, now.timeIntervalSince(date))
        if seconds < 60 { return "agora" }
        if seconds < 3600 { return "há \(Int(seconds / 60)) min" }
        if seconds < 86_400 { return "há \(Int(seconds / 3600)) h" }
        let days = Int(seconds / 86_400)
        return days == 1 ? "há 1 dia" : "há \(days) dias"
    }

    static func percent(_ value: Double) -> String {
        "\(Int(value.rounded()))%"
    }

    /// One line for an agent without data. `kind` picks the hint.
    static func problem(_ problem: UsageProblem, kind: UsageSourceKind?) -> String {
        switch problem {
        case .unsupported: "Sem fonte de limites"
        case .statusLineNotEnabled: "Ative em Ajustes"
        case .noDataYet:
            switch kind {
            case .claudeStatusLine: "Aparece depois da primeira resposta (Pro ou Max)"
            case .codexSessions: "Aparece depois de usar o Codex"
            default: "Sem dados ainda"
            }
        case .notInstalled: "Não encontrado no PATH"
        case .commandFailed: "Não deu para ler"
        case .unrecognizedOutput: "Resposta não reconhecida"
        }
    }

    /// Detail for the tooltip.
    static func problemDetail(_ problem: UsageProblem) -> String? {
        switch problem {
        case .commandFailed(let line): line
        case .notInstalled(let executable): "\(executable) não está no PATH do login shell."
        case .unrecognizedOutput: "O formato da resposta mudou. Atualize o Notchestra."
        case .statusLineNotEnabled: "Ajustes > Limites de uso > Ativar limites do Claude."
        default: nil
        }
    }

    /// "Claude Code está em 85% da janela de 5h, reseta às 23:40."
    static func alert(_ alert: UsageAlert, agentName: String, now: Date) -> String {
        var text = "\(agentName) está em \(percent(alert.percent)) \(phrase(alert.window))"
        if let reset = reset(alert.window.resetsAt, now: now) { text += ", \(reset)" }
        text += "."
        return text
    }

    /// Accessibility summary of a window.
    static func spoken(_ window: UsageWindow, now: Date) -> String {
        var text = "\(percent(window.currentPercent(now: now))) usado \(phrase(window))"
        if let reset = reset(window.resetsAt, now: now) { text += ", \(reset)" }
        return text
    }
}
