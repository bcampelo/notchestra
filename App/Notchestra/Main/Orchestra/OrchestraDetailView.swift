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
        FilledScrollView {
            VStack(alignment: .leading, spacing: 18) {
                OrchestraHeaderView(
                    state: state, catalog: model.run.catalog, agentName: model.run.agentName, isLive: isLive,
                    isCancelling: isLive && orchestras.isCancelling,
                    onPause: orchestras.pause, onResume: orchestras.resume, onCancel: orchestras.cancel,
                    viewMode: hasPlan ? Binding(get: { mode }, set: { orchestras.pickView($0, of: id) }) : nil,
                    showsStateLine: !(hasPlan && mode == .stage)
                )
                content
            }
            .padding(.horizontal, 24)
            .padding(.top, 20)
            .padding(.bottom, 18)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .navigationTitle("Orquestra")
    }

    /// Estimated and real per agent, once the orchestra ended with a plan.
    @ViewBuilder
    private var costPanel: some View {
        if state.isFinished, hasPlan {
            OrchestraCostPanel(summary: state.costSummary, maestro: state.maestro, catalog: model.run.catalog, agentName: model.run.agentName)
        }
    }

    /// The card at the end, with "Copiar imagem" and "Abrir PR".
    @ViewBuilder
    private var summaryCard: some View {
        if state.isFinished, hasPlan {
            let catalog = model.run.catalog ?? AgentCatalog(agents: [])
            let profiles = (try? orchestras.profiles().get()) ?? .standard
            let offers = orchestras.offersPullRequest(state)
            OrchestraSummaryCard(
                state: state, summary: OrchestraSummary.make(state: state, catalog: catalog, profiles: profiles),
                catalog: model.run.catalog, agentName: model.run.agentName,
                pullRequest: orchestras.pullRequestStatus(of: id), showsPullRequest: offers,
                onOpenPullRequest: { orchestras.openPullRequest(id, catalog: model.run.catalog) },
                onCheckPullRequest: { orchestras.checkPullRequest(id, force: true) }
            )
            .onAppear { orchestras.checkPullRequest(id) }
        }
    }

    @ViewBuilder
    private var content: some View {
        if hasPlan, mode == .stage {
            OrchestraStageView(
                state: state, stage: orchestras.stage(of: id), catalog: model.run.catalog, agentName: model.run.agentName,
                isLive: isLive,
                onOpenRun: { model.openTaskRun($0) },
                onRespond: { request, option in orchestras.respond(to: request, option: option, channel: "window") },
                onTakeOver: { model.takeOver($0, of: id) },
                showsPit: Bindable(orchestras).showsPit
            )
            summaryCard
            OrchestraResultPanel(state: state)
            costPanel
        } else if isLive, let request = state.pendingPlanApproval {
            ScoreApprovalView(model: model, state: state, request: request)
        } else if let score = state.score, !score.tasks.isEmpty {
            if isLive {
                let decisions = state.pendingApprovals.filter { $0.kind != .planApproval }
                OrchestraDecisionsPanel(requests: decisions, testResult: state.lastTestResult) { request, option in
                    orchestras.respond(to: request, option: option, channel: "window")
                }
            }
            if !score.summary.isEmpty {
                Text(score.summary)
                    .font(Theme.bodyFont)
                    .lineSpacing(Theme.bodyLineSpacing)
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            ScrollView(.horizontal) {
                let stage = orchestras.stage(of: id)
                let costs = state.costSummary
                ScoreGraphView(score: score, state: state, cardHeight: ScoreCardView.height) { task in
                    let progress = state.progress(of: task.id)
                    ScoreCardView(
                        task: task, progress: progress, catalog: model.run.catalog,
                        agentName: model.run.agentName, verdicts: stage.log(of: task.id).verdicts,
                        cost: costs.task(task.id),
                        terminal: progress.currentRunId == nil ? nil : TaskTerminalTarget(orchestraId: id, taskId: task.id),
                        onTakeOver: isLive && (state.canTakeOver(task.id) || progress.status == .takenOver)
                            ? { model.takeOver(task.id, of: id) } : nil
                    ) {
                        if let runId = progress.currentRunId { model.openTaskRun(runId) }
                    }
                }
                .padding(.vertical, 6)
                .padding(.horizontal, 2)
            }
            .scrollIndicators(.automatic)
            summaryCard
            OrchestraResultPanel(state: state)
            costPanel
        } else if state.phase == .planning || state.phase == .idle {
            DetailPanel(title: "\(Mascot.name) planejando", tint: Theme.accent) {
                HStack(spacing: 12) {
                    MascotView(pose: MascotPose.of(orchestra: state), width: 46)
                    Text("Lendo o projeto e dividindo o pedido em tarefas.")
                        .font(Theme.bodyFont)
                        .foregroundStyle(Theme.textSecondary)
                }
                ForEach(Array(state.maestroLines.enumerated()), id: \.offset) { _, line in
                    Text(line)
                        .font(Theme.monoBody)
                        .foregroundStyle(Theme.textTertiary)
                        .lineLimit(1)
                }
            }
        } else {
            summaryCard
            OrchestraResultPanel(state: state)
            costPanel
        }
    }
}

/// End of the orchestra, and the maestro's final review: the outcome pill, the detail, one verdict
/// per review with its issues, and where the result is.
struct OrchestraResultPanel: View {
    let state: OrchestraState

    var body: some View {
        if !state.finalVerdicts.isEmpty || state.finalReviewDetail != nil || state.isFinished || isReviewing || isTesting {
            DetailPanel(title: "Resultado", tint: tint) {
                if let outcome = state.outcome {
                    StatePill(text: outcome.title, color: outcome.color)
                    if let detail = state.detail {
                        Text(detail)
                            .font(Theme.bodyFont)
                            .lineSpacing(Theme.bodyLineSpacing)
                            .foregroundStyle(Theme.textPrimary)
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                } else if isReviewing {
                    HStack(spacing: 10) {
                        LED(color: Theme.accent)
                        Text("O maestro está conferindo o resultado inteiro contra o pedido.")
                            .font(Theme.bodyFont)
                            .foregroundStyle(Theme.textSecondary)
                    }
                } else if isTesting, state.pendingApprovals.isEmpty {
                    HStack(spacing: 10) {
                        LED(color: Theme.accent)
                        Text("Rodando \(state.testCommand?.display ?? "os testes") no branch de integração.")
                            .font(Theme.bodyFont)
                            .foregroundStyle(Theme.textSecondary)
                    }
                    if !state.testLines.isEmpty { TestOutputTail(lines: state.testLines) }
                }
                ForEach(Array(state.testResults.enumerated()), id: \.offset) { _, result in
                    HStack(alignment: .center, spacing: 10) {
                        SilkLabel(result.wave == 0 ? "Testes" : "Testes depois da onda \(result.wave)")
                        StatePill(text: result.pillTitle, color: result.pillColor)
                        Text(result.text)
                            .font(Theme.monoBody)
                            .foregroundStyle(Theme.textSecondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .textSelection(.enabled)
                    }
                }
                ForEach(state.finalVerdicts.keys.sorted(), id: \.self) { wave in
                    if let verdict = state.finalVerdicts[wave] {
                        Rectangle().fill(Theme.hairline).frame(height: 1)
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(spacing: 10) {
                                SilkLabel(wave == 0 ? "Revisão final" : "Revisão depois da onda \(wave)")
                                StatePill(text: verdict.approved ? "Aprovada" : "Reprovada",
                                          color: verdict.approved ? Theme.successText : Theme.dangerText)
                            }
                            Text(verdict.summary)
                                .font(Theme.bodyFont)
                                .foregroundStyle(Theme.textPrimary)
                                .textSelection(.enabled)
                                .fixedSize(horizontal: false, vertical: true)
                            ForEach(Array(verdict.issues.enumerated()), id: \.offset) { _, issue in
                                HStack(alignment: .firstTextBaseline, spacing: 8) {
                                    SeverityBadge(severity: issue.severity)
                                    Text(issue.description + (issue.file.map { " · \($0)" } ?? ""))
                                        .font(.system(size: 12.5))
                                        .foregroundStyle(Theme.textSecondary)
                                        .textSelection(.enabled)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                        }
                    }
                }
                if let detail = state.finalReviewDetail, state.finalVerdicts[state.wave] == nil {
                    Text(detail).font(Theme.bodyFont).foregroundStyle(Theme.dangerText)
                }
                if state.outcome != nil, let branch = state.integrationBranch {
                    (Text("Revise o branch ") + Text(branch).font(Theme.mono).foregroundStyle(Theme.textSecondary)
                        + Text(" e mescle no main quando quiser. A orquestra nunca toca no main."))
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.textTertiary)
                        .textSelection(.enabled)
                }
            }
        }
    }

    private var isReviewing: Bool {
        if case .reviewing = state.phase { true } else { false }
    }

    private var isTesting: Bool {
        if case .testing = state.phase { true } else { false }
    }

    private var tint: Color? {
        switch state.outcome {
        case .approved, .completed: Theme.success
        case .failed, .notApproved: Theme.danger
        case .partial: Theme.accent
        case .planCancelled, .cancelled: nil
        case nil: isReviewing || isTesting ? Theme.accent : nil
        }
    }
}
