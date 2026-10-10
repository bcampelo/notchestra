import Foundation

/// The maestro strip at the top of the stage: what the maestro is doing, one line about it, the
/// progress (one pip per task, "4/7 · onda 1") and the time.
public struct MaestroSummary: Sendable, Equatable {
    public enum Mood: Sendable, Equatable {
        case planning
        /// Tasks are playing.
        case conducting
        /// A task or the final review waits for the user.
        case waitingForYou
        case paused
        case finalReview
        /// The tests run on the integration branch.
        case testing
        case finished(OrchestraOutcome)
    }

    /// One task on the progress bar, in plan order.
    public enum Pip: Sendable, Equatable {
        case done
        case active
        case decision
        /// Can start now, waits for a slot.
        case queued
        case waiting
    }

    public let mood: Mood
    public let line: String
    public let done: Int
    public let total: Int
    public let wave: Int
    public let pips: [Pip]

    public init(state: OrchestraState, stage: OrchestraStage = OrchestraStage()) {
        let progress = state.progress
        done = progress.done
        total = progress.total
        wave = state.wave
        pips = state.orderedTasks.map { task in
            switch state.progress(of: task.id).status {
            case .merged, .skipped: .done
            case .running, .resolvingConflict, .takenOver: .active
            case .waitingDecision: .decision
            case .cancelled: .waiting
            case .pending: task.dependsOn.allSatisfy { state.progress(of: $0).status.isDone } ? .queued : .waiting
            }
        }
        switch state.phase {
        case .idle, .planning: mood = .planning
        case .awaitingApproval: mood = .waitingForYou
        case .testing: mood = state.pendingApprovals.isEmpty ? .testing : .waitingForYou
        case .reviewing: mood = state.pendingApprovals.isEmpty ? .finalReview : .waitingForYou
        case .finished(let outcome): mood = .finished(outcome)
        case .running:
            if state.pendingApprovals.contains(where: { $0.kind != .planApproval }) {
                mood = .waitingForYou
            } else {
                mood = state.isPaused ? .paused : .conducting
            }
        }
        line = Self.line(state: state, stage: stage)
    }

    /// The maestro's own last line while it plans or reviews; otherwise what the tasks are doing:
    /// "T1 mesclada na integração. T2, T3 e T4 tocando. T5 parou e espera você."
    static func line(state: OrchestraState, stage: OrchestraStage) -> String {
        switch state.phase {
        case .idle, .planning:
            return state.maestroLines.last ?? "Lendo o projeto e dividindo o pedido em tarefas."
        case .testing:
            if !state.pendingApprovals.isEmpty { return "Os testes falharam. Decida se segue, corrige ou cancela." }
            return state.testLines.last ?? "Rodando \(state.testCommand?.display ?? "os testes") no branch de integração."
        case .reviewing:
            return state.maestroLines.last ?? "Conferindo o resultado inteiro contra o pedido."
        case .awaitingApproval:
            return "Plano pronto. Confira e aprove para começar."
        case .finished(let outcome):
            return Self.finishedLine(outcome)
        case .running:
            break
        }
        let tasks = state.orderedTasks
        var parts: [String] = []
        // The task merged last: by the stage's clock, by plan order when there is none.
        let merged = tasks.filter { state.progress(of: $0.id).status == .merged }
        let stamped = merged.compactMap { task in stage.log(of: task.id).mergedAt.map { (task, $0) } }
        if let latest = stamped.max(by: { $0.1 < $1.1 })?.0 ?? merged.last {
            parts.append("\(latest.id.uppercased()) mesclada na integração.")
        }
        let playing = state.runningTasks.map { $0.id.uppercased() }
        if !playing.isEmpty { parts.append("\(Self.list(playing)) tocando.") }
        let taken = state.takenOverTasks.map { $0.id.uppercased() }
        if !taken.isEmpty {
            parts.append(taken.count == 1 ? "\(taken[0]) está com você." : "\(Self.list(taken)) estão com você.")
        }
        let stopped = tasks.filter { state.progress(of: $0.id).status == .waitingDecision }.map { $0.id.uppercased() }
        if !stopped.isEmpty {
            parts.append(stopped.count == 1 ? "\(stopped[0]) parou e espera você." : "\(Self.list(stopped)) pararam e esperam você.")
        }
        if state.isPaused { parts.append("Pausada: nenhuma tarefa nova começa.") }
        return parts.isEmpty ? "Esperando a próxima tarefa." : parts.joined(separator: " ")
    }

    private static func finishedLine(_ outcome: OrchestraOutcome) -> String {
        switch outcome {
        case .approved: "Revisão final aprovada. O branch de integração está pronto."
        case .completed: "Todas as tarefas mescladas."
        case .partial: "Terminou com tarefas puladas."
        case .notApproved: "Terminou sem a aprovação da revisão final."
        case .planCancelled: "O plano não foi aprovado."
        case .cancelled: "Orquestra cancelada."
        case .failed: "A orquestra falhou."
        }
    }

    /// "T2", "T2 e T3", "T2, T3 e T4".
    public static func list(_ items: [String]) -> String {
        guard items.count > 1 else { return items.first ?? "" }
        return items.dropLast().joined(separator: ", ") + " e " + items.last!
    }
}
