import Foundation
import NotchestraCore

/// Text shown for a run. Display only; the state itself comes from the core.
extension RunState {
    /// "rodada 2/5" (compact island).
    var compactRoundLabel: String {
        round == 0 ? "iniciando" : "rodada \(round)/\(maxRounds)"
    }

    /// "R2/5" (compact and expanded island, SF Mono).
    var shortRoundLabel: String {
        round == 0 ? "R–" : "R\(round)/\(maxRounds)"
    }

    /// "Rodada 2/5" (expanded island).
    var roundLabel: String {
        round == 0 ? "Iniciando" : "Rodada \(round)/\(maxRounds)"
    }

    var resultSymbol: String {
        switch tone {
        case .success: "checkmark.circle.fill"
        case .neutral: "stop.circle.fill"
        case .failure, nil: "xmark.circle.fill"
        }
    }

    var resultTitle: String {
        switch phase {
        case .idle, .starting, .running: "Em andamento"
        case .failed: "Erro na execução"
        case .finished(let outcome):
            switch outcome {
            case .approved: "Aprovado"
            case .maxRoundsReached: "Reprovado"
            case .executorFailed: "O executor falhou"
            case .reviewerFailed: "O revisor falhou"
            case .invalidVerdict: "Veredito inválido"
            case .cancelled: "Cancelado"
            }
        }
    }

    /// Verdict summary when there is one, otherwise the reason of the ending.
    var resultSubtitle: String? {
        switch outcome {
        case .approved:
            let summary = lastVerdict?.verdict.summary
            return ["Rodada \(round) de \(maxRounds)", summary].compactMap { $0 }.joined(separator: " · ")
        case .maxRoundsReached:
            let summary = lastVerdict?.verdict.summary
            return ["\(maxRounds) rodadas sem aprovação", summary].compactMap { $0 }.joined(separator: " · ")
        case .cancelled:
            return round == 0 ? nil : "Parou na rodada \(round) de \(maxRounds)"
        default:
            return detail
        }
    }
}

extension AgentRole {
    var label: String {
        switch self {
        case .executor: "Executor"
        case .reviewer: "Revisor"
        }
    }

    /// "Executando" / "Revisando".
    var workingLabel: String {
        switch self {
        case .executor: "Executando"
        case .reviewer: "Revisando"
        }
    }
}

enum Formatters {
    /// "42 s", "3 min 05 s", "1 h 02 min".
    static func elapsed(_ seconds: TimeInterval) -> String {
        let total = Int(seconds)
        if total < 60 { return "\(total) s" }
        if total < 3600 { return String(format: "%d min %02d s", total / 60, total % 60) }
        return String(format: "%d h %02d min", total / 3600, (total % 3600) / 60)
    }
}
