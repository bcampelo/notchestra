import NotchestraCore
import SwiftUI

extension OrchestraState.TaskStatus {
    var title: String {
        switch self {
        case .pending: "Na fila"
        case .running: "Rodando"
        case .resolvingConflict: "Resolvendo conflito"
        case .waitingDecision: "Precisa de decisão"
        case .takenOver: "Com você"
        case .merged: "Mesclada"
        case .skipped: "Pulada"
        case .cancelled: "Cancelada"
        }
    }

    var symbol: String {
        switch self {
        case .pending: "circle.dashed"
        case .running: "circle.dotted.circle.fill"
        case .resolvingConflict: "arrow.triangle.merge"
        case .waitingDecision: "exclamationmark.circle.fill"
        case .takenOver: "person.crop.circle.fill"
        case .merged: "checkmark.circle.fill"
        case .skipped: "arrow.uturn.forward.circle"
        case .cancelled: "stop.circle.fill"
        }
    }

    var color: Color {
        switch self {
        case .pending, .skipped, .cancelled: StatusColor.neutral
        case .running: StatusColor.running
        case .resolvingConflict, .waitingDecision, .takenOver: StatusColor.warning
        case .merged: StatusColor.success
        }
    }
}

extension OrchestraOutcome {
    var title: String {
        switch self {
        case .approved: "Aprovada"
        case .completed: "Concluída"
        case .partial: "Concluída em parte"
        case .notApproved: "Sem aprovação final"
        case .planCancelled: "Plano recusado"
        case .cancelled: "Cancelada"
        case .failed: "Falhou"
        }
    }

    var symbol: String {
        switch self {
        case .approved, .completed: "checkmark.circle.fill"
        case .partial, .notApproved: "exclamationmark.triangle.fill"
        case .planCancelled, .cancelled: "stop.circle.fill"
        case .failed: "xmark.octagon.fill"
        }
    }

    var color: Color {
        switch self {
        case .approved, .completed: StatusColor.success
        case .partial, .notApproved: StatusColor.warning
        case .planCancelled, .cancelled: StatusColor.neutral
        case .failed: StatusColor.failure
        }
    }
}

extension OrchestraState {
    /// Status pill of the header and the list.
    var phaseTitle: String {
        switch phase {
        case .idle: "Começando"
        case .planning: "Maestro planejando"
        case .awaitingApproval: "Plano pronto"
        case .running: hasDecision ? "Precisa de decisão" : (isPaused ? "Pausada" : "Rodando")
        case .testing: hasDecision ? "Precisa de decisão" : "Testando"
        case .reviewing(let wave): wave == 0 ? "Revisão final" : "Revisão final · onda \(wave)"
        case .finished(let outcome): outcome.title
        }
    }

    var phaseSymbol: String {
        switch phase {
        case .idle, .planning: "wand.and.stars"
        case .awaitingApproval: "hand.raised.fill"
        case .running: hasDecision ? "exclamationmark.circle.fill" : (isPaused ? "pause.circle.fill" : "circle.dotted.circle.fill")
        case .testing: hasDecision ? "exclamationmark.circle.fill" : "testtube.2"
        case .reviewing: "checklist"
        case .finished(let outcome): outcome.symbol
        }
    }

    var phaseColor: Color {
        switch phase {
        case .idle, .planning, .reviewing: StatusColor.running
        case .testing: hasDecision ? StatusColor.warning : StatusColor.running
        case .awaitingApproval: StatusColor.warning
        case .running: isPaused || hasDecision ? StatusColor.warning : StatusColor.running
        case .finished(let outcome): outcome.color
        }
    }

    /// Agents or the maestro work now: the pill dot glows like a lit LED.
    var isPlaying: Bool {
        switch phase {
        case .planning, .reviewing: true
        case .testing: !hasDecision
        case .running: !isPaused
        default: false
        }
    }

    /// A failed task or the final review waits for the user.
    var hasDecision: Bool { !isFinished && pendingApprovals.contains { $0.kind != .planApproval } }
}

extension OrchestraRecord {
    /// Status for the list, when the state is not loaded.
    var statusTitle: String {
        if let outcome { return outcome.title }
        return isOpen ? "Em andamento" : "Erro"
    }

    var statusSymbol: String { outcome?.symbol ?? (isOpen ? "circle.dotted.circle.fill" : "exclamationmark.circle.fill") }
    var statusColor: Color { outcome?.color ?? (isOpen ? StatusColor.running : StatusColor.failure) }

    var requestSummary: String {
        config.request.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
            .first { !$0.isEmpty } ?? "Sem pedido"
    }

    var projectName: String { URL(fileURLWithPath: config.workingDirectory).lastPathComponent }
}

extension TaskKind {
    var title: String {
        switch self {
        case .code: "Código"
        case .tests: "Testes"
        case .ui: "Interface"
        case .docs: "Docs"
        case .research: "Pesquisa"
        case .refactor: "Refatoração"
        }
    }
}

extension RoutingReason {
    /// The router's reason in Portuguese, one sentence per part.
    func text(agentName: (String) -> String) -> String {
        var parts: [String] = []
        if let choice, executorSource != .user {
            parts.append(choice.text)
            if executorSource == .maestro { parts.append("O maestro também sugeriu.") }
        } else {
            switch executorSource {
            case .maestro: parts.append("Executor sugerido pelo maestro.")
            case .policy: parts.append("Executor do routing.json para este tipo e complexidade.")
            case .user: parts.append("Executor escolhido por você.")
            case nil: parts.append("Nenhum executor disponível.")
            }
        }
        if executorSource != .user {
            for demotion in choice?.demoted ?? [] {
                parts.append(
                    "\(demotion.label) descartado. Aprovou \(demotion.approved) de \(demotion.samples) em \(demotion.kind.title.lowercased()) nível \(demotion.complexity)."
                )
            }
        }
        switch reviewerSource {
        case .user: parts.append("Revisor escolhido por você.")
        case nil: parts.append("Nenhum revisor disponível.")
        case .policy, .maestro:
            parts.append(reviewerOtherFamily ? "Revisor de outra família de modelo." : "Revisor da mesma família (não havia outro).")
        }
        if let reviewer = reviewerChoice, reviewer.belowLevel, reviewerSource != .user {
            parts.append("Nenhum revisor chega ao nível \(reviewer.requiredLevel); \(reviewer.label) é o mais forte disponível.")
        }
        if overLimit { parts.append("Todos os executores estão no limite; a tarefa espera uma vaga.") }
        if !skipped.isEmpty {
            parts.append("Pulados: " + skipped.map { "\(agentName($0.agentId)) (\($0.reason.text))" }.joined(separator: ", ") + ".")
        }
        return parts.joined(separator: " ")
    }
}

extension RoutingReason.Choice {
    /// "Sonnet. Dá conta de complexidade 2 e custa 5x menos que Opus."
    var text: String {
        if belowLevel {
            return "\(label). Nenhum disponível chega ao nível \(requiredLevel) em \(kind.title.lowercased()); é o mais forte que há."
        }
        let handles = "\(label). Dá conta de complexidade \(requiredLevel)"
        guard let runnerUpLabel else { return "\(handles) e é o único disponível que dá." }
        switch saving {
        case .times(let times): return "\(handles) e custa \(times)x menos que \(runnerUpLabel)."
        case .percent(let percent): return "\(handles) e custa \(percent)% menos que \(runnerUpLabel)."
        case .same, nil:
            switch tieBreak {
            case .history: return "\(handles). Custa o mesmo que \(runnerUpLabel) e tem histórico melhor."
            case .speed: return "\(handles). Custa o mesmo que \(runnerUpLabel) e é mais rápido."
            case .maestro: return "\(handles). Custa o mesmo que \(runnerUpLabel) e o maestro sugeriu."
            case .order, nil: return "\(handles). Custa o mesmo que \(runnerUpLabel) e vem antes no routing.json."
            }
        }
    }
}

extension RoutingReason.SkipReason {
    var text: String {
        switch self {
        case .notInCatalog: "não está no agents.json"
        case .notInstalled: "não instalado"
        case .failedLastCheck: "falhou no último teste"
        case .overQuota(let percent, let window): "\(percent)% da cota \(window.shortTitle)"
        case .atLimit(let count): count == 1 ? "já tem 1 tarefa ao mesmo tempo" : "já tem \(count) tarefas ao mesmo tempo"
        case .sameAsExecutor: "é o executor"
        case .notAnExecutor: "não executa no routing.json"
        case .excluded: "já tentou esta tarefa"
        }
    }
}

extension UsageWindow.Span {
    var shortTitle: String {
        switch self {
        case .fiveHours: "de 5h"
        case .day: "do dia"
        case .week: "da semana"
        case .month: "do mês"
        case .unknown: "da janela"
        }
    }
}

extension Color {
    /// Channel color of an agent of the catalog (its `color` in agents.json or the MASTER default).
    init(agentId: String, catalog: AgentCatalog?) {
        self = Theme.channel(agentId: agentId, catalog: catalog)
    }
}

extension TestGateResult {
    /// One line in Portuguese: "swift test passou em 42 s · 12 tests passed", "sem testes".
    var text: String {
        let command = self.command?.display ?? "os testes"
        let time = PullRequestBody.duration(durationSeconds)
        let last = lastLine.map { " · \($0)" } ?? ""
        switch status {
        case .passed: return "\(command) passou em \(time)\(last)"
        case .failed: return "\(command) falhou (código \(exitCode ?? 1)) em \(time)\(last)"
        case .couldNotRun: return "\(command) não rodou: \(detail ?? "erro desconhecido")"
        case .noTests: return "Sem testes detectados no projeto. A orquestra seguiu."
        case .skipped: return "Desligados nesta orquestra."
        }
    }
}

extension TestGateResult {
    var pillTitle: String {
        switch status {
        case .passed: "Passaram"
        case .failed: "Falharam"
        case .couldNotRun: "Não rodaram"
        case .noTests: "Sem testes"
        case .skipped: "Desligados"
        }
    }

    var pillColor: Color {
        switch status {
        case .passed: Theme.successText
        case .failed, .couldNotRun: Theme.dangerText
        case .noTests, .skipped: Theme.textTertiary
        }
    }
}
