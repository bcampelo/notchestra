import NotchestraCore
import SwiftUI

/// Detail of "Orquestras": header and the stage (Palco) or the score (Partitura). Clicking a tile or
/// a card opens the run of the task (`RunDetailView`, with a way back).
struct OrchestraDetailView: View {
    @Bindable var model: MainWindowModel
    let id: String
    let state: OrchestraState

    private var orchestras: OrchestraModel { model.orchestras }
    private var isLive: Bool { orchestras.isLive(id) }
    private var mode: OrchestraViewChoice.Mode { orchestras.viewMode(of: id, state: state) }
    private var hasPlan: Bool { !(state.score?.tasks.isEmpty ?? true) }

    var body: some View {
        ScrollView([.vertical]) {
            VStack(alignment: .leading, spacing: 20) {
                OrchestraHeaderView(
                    state: state, catalog: model.run.catalog, agentName: model.run.agentName, isLive: isLive,
                    isCancelling: isLive && orchestras.isCancelling,
                    onPause: orchestras.pause, onResume: orchestras.resume, onCancel: orchestras.cancel,
                    viewMode: hasPlan ? Binding(get: { mode }, set: { orchestras.pickView($0, of: id) }) : nil
                )
                content
            }
            .padding(24)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .navigationTitle("Orquestra")
    }

    @ViewBuilder
    private var content: some View {
        if hasPlan, mode == .stage {
            OrchestraStageView(
                state: state, stage: orchestras.stage(of: id), catalog: model.run.catalog, agentName: model.run.agentName,
                isLive: isLive,
                onOpenRun: { model.openTaskRun($0) },
                onRespond: { request, option in orchestras.respond(to: request, option: option, channel: "window") }
            )
            OrchestraResultPanel(state: state)
        } else if isLive, let request = state.pendingPlanApproval {
            ScoreApprovalView(model: model, state: state, request: request)
        } else if let score = state.score, !score.tasks.isEmpty {
            if isLive {
                let decisions = state.pendingApprovals.filter { $0.kind != .planApproval }
                OrchestraDecisionsPanel(requests: decisions) { request, option in
                    orchestras.respond(to: request, option: option, channel: "window")
                }
            }
            if !score.summary.isEmpty {
                Text(score.summary)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            ScrollView(.horizontal) {
                ScoreGraphView(score: score, state: state) { task in
                    ScoreCardView(
                        task: task, progress: state.progress(of: task.id), catalog: model.run.catalog,
                        agentName: model.run.agentName
                    ) {
                        if let runId = state.progress(of: task.id).currentRunId { model.openTaskRun(runId) }
                    }
                }
                .padding(.vertical, 6)
                .padding(.horizontal, 2)
            }
            .scrollIndicators(.automatic)
            OrchestraResultPanel(state: state)
        } else if state.phase == .planning || state.phase == .idle {
            DetailPanel(title: "Maestro planejando", systemImage: "wand.and.stars") {
                HStack(spacing: 10) {
                    ProgressView().controlSize(.small)
                    Text("Lendo o projeto e dividindo o pedido em tarefas.")
                        .foregroundStyle(.secondary)
                }
                ForEach(Array(state.maestroLines.enumerated()), id: \.offset) { _, line in
                    Text(line)
                        .font(.system(.callout, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
        } else {
            OrchestraResultPanel(state: state)
        }
    }
}

/// End of the orchestra, and the maestro's final review.
struct OrchestraResultPanel: View {
    let state: OrchestraState

    var body: some View {
        if !state.finalVerdicts.isEmpty || state.finalReviewDetail != nil || state.isFinished || isReviewing {
            DetailPanel(title: "Resultado", systemImage: "checklist") {
                if let outcome = state.outcome {
                    Label(outcome.title, systemImage: outcome.symbol)
                        .font(.headline)
                        .foregroundStyle(outcome.color)
                    if let detail = state.detail {
                        Text(detail)
                            .font(.callout)
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                } else if isReviewing {
                    HStack(spacing: 10) {
                        ProgressView().controlSize(.small)
                        Text("O maestro está conferindo o resultado inteiro contra o pedido.")
                            .foregroundStyle(.secondary)
                    }
                }
                ForEach(state.finalVerdicts.keys.sorted(), id: \.self) { wave in
                    if let verdict = state.finalVerdicts[wave] {
                        Divider()
                        VStack(alignment: .leading, spacing: 6) {
                            Label(
                                (wave == 0 ? "Revisão final" : "Revisão depois da onda \(wave)") + (verdict.approved ? ": aprovada" : ": reprovada"),
                                systemImage: verdict.approved ? "checkmark.seal.fill" : "xmark.seal.fill"
                            )
                            .font(.callout.weight(.semibold))
                            .foregroundStyle(verdict.approved ? StatusColor.success : StatusColor.failure)
                            Text(verdict.summary).font(.callout).textSelection(.enabled)
                            ForEach(Array(verdict.issues.enumerated()), id: \.offset) { _, issue in
                                Text("• [\(issue.severity.rawValue)] \(issue.description)" + (issue.file.map { " (\($0))" } ?? ""))
                                    .font(.callout)
                                    .foregroundStyle(.secondary)
                                    .textSelection(.enabled)
                            }
                        }
                    }
                }
                if let detail = state.finalReviewDetail, state.finalVerdicts[state.wave] == nil {
                    Text(detail).font(.callout).foregroundStyle(StatusColor.failure)
                }
                if state.outcome != nil, let branch = state.integrationBranch {
                    Text("Revise o branch \(branch) e mescle no main quando quiser. A orquestra nunca toca no main.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private var isReviewing: Bool {
        if case .reviewing = state.phase { true } else { false }
    }
}
