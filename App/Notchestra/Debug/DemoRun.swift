#if DEBUG
import Foundation
import NotchestraCore

/// Debug only: plays a fake run in the island, to check the visuals without calling any agent.
@MainActor
enum DemoRun {
    private static var task: Task<Void, Never>?

    static func play(on viewModel: RunViewModel, approve: Bool) {
        task?.cancel()
        viewModel.setAgentNames(["kiro": "Kiro", "claude": "Claude Code"])
        viewModel.begin()
        viewModel.onCancel = {
            task?.cancel()
            viewModel.apply(.runFinished(.cancelled))
            viewModel.setDetail("Run was cancelled.")
            viewModel.onRunEnded?(viewModel.state)
        }
        let rejected = Verdict(approved: false, summary: "Faltou tratar o caso de lista vazia.", issues: [
            .init(severity: .high, description: "Crash com lista vazia", file: "Sources/X.swift"),
        ])
        let approved = Verdict(approved: true, summary: "Todos os critérios atendidos.", issues: [])

        task = Task {
            @MainActor func step(_ event: RunEvent, wait seconds: Double = 0.8) async throws {
                try await Task.sleep(for: .seconds(seconds))
                viewModel.apply(event)
            }
            do {
                try await step(.runStarted(runId: "demo", workflow: ReviewLoop.name))
                for round in 1...2 {
                    try await step(.roundStarted(round: round, maxRounds: 5), wait: 0.3)
                    try await step(.agentStarted(agentId: "kiro", role: .executor), wait: 0.2)
                    for line in ["Lendo o projeto…", "Editando Sources/X.swift", "Rodando swift test", "Pronto."] {
                        try await step(.agentOutput(agentId: "kiro", line: line), wait: 1.2)
                    }
                    try await step(.agentFinished(agentId: "kiro", exitCode: 0, duration: .seconds(5)))
                    try await step(.agentStarted(agentId: "claude", role: .reviewer), wait: 0.2)
                    for line in ["git diff HEAD~1", "Conferindo os critérios"] {
                        try await step(.agentOutput(agentId: "claude", line: line), wait: 1.5)
                    }
                    let isLast = round == 2
                    try await step(.verdict(round: round, isLast && approve ? approved : rejected))
                    try await step(.agentFinished(agentId: "claude", exitCode: 0, duration: .seconds(3)), wait: 0.1)
                }
                try await step(.runFinished(approve ? .approved : .maxRoundsReached), wait: 0.3)
                viewModel.onRunEnded?(viewModel.state)
            } catch {}
        }
    }
}
#endif
