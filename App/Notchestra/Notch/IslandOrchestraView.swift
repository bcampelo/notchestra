import NotchestraCore
import SwiftUI

/// The orchestra in the island: the decision it waits for (the mascot asking, with Aprovar and Ver),
/// its progress with the last action of each agent, or the result.
struct IslandOrchestraView: View {
    let viewModel: RunViewModel
    let mode: IslandMode


    private var state: OrchestraState? { viewModel.orchestra }
    private func name(_ id: String) -> String { viewModel.agentName(id) }

    var body: some View {
        if let state {
            switch mode {
            case .orchestraApproval: approval(state)
            case .orchestraResult: result(state)
            default: progress(state)
            }
        }
    }

    private func mascot(_ state: OrchestraState) -> some View {
        MascotView(pose: viewModel.mascotPose(for: mode), baton: viewModel.orchestraBaton)
    }

    // MARK: Decision (`Notch.dc.html`, state 3)

    private func approval(_ state: OrchestraState) -> some View {
        let request = state.pendingApprovals.first
        let isPlan = request?.kind == .planApproval
        let detail = isPlan ? state.request : (request?.detail ?? "")
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                mascot(state)
                IslandTitle(title: state.islandApprovalTitle ?? "A orquestra precisa de você",
                            subtitle: subtitle(state, request: request))
            }
            if !detail.isEmpty {
                Text(detail)
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(Color(light: 0xA35F00, dark: 0xF5C46A))
                    .lineLimit(2)
                    .truncationMode(.tail)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .background(Color(light: 0xEFEBE3, dark: 0x0E0E11), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Theme.accent.opacity(0.25), lineWidth: 1))
                    .help(detail)
            }
            HStack(spacing: 8) {
                Spacer()
                Button("Ver") { viewModel.openOrchestraInWindow() }
                    .islandButton()
                    .help(isPlan ? "Abrir o plano na janela para conferir e editar" : "Abrir a orquestra na janela")
                    .checkAnchor("island-orchestra-view")
                if request != nil, isPlan {
                    Button("Aprovar") { viewModel.onApproveOrchestraPlan?() }
                        .islandButton(.primary)
                        .keyboardShortcut(.defaultAction)
                        .help("Aprovar o plano como está e começar")
                        .checkAnchor("island-orchestra-approve")
                } else if let request, let skip = request.option(id: OrchestraApprovals.TaskOption.skip) {
                    Button(skip.label == "Skip task" ? "Pular" : skip.label) {
                        viewModel.onRespondOrchestra?(request, skip.id)
                    }
                    .islandButton()
                    .help("Deixar a tarefa (e as que dependem dela) de fora e seguir")
                    if request.option(id: OrchestraApprovals.TaskOption.retry) != nil {
                        Button("Outro agente") { viewModel.onRespondOrchestra?(request, OrchestraApprovals.TaskOption.retry) }
                            .islandButton(.primary)
                            .help("Tentar de novo com outro executor")
                    }
                }
            }
        }
    }

    /// "loja-online · confira antes de começar", or "loja-online · Migração do banco" for a task.
    private func subtitle(_ state: OrchestraState, request: ApprovalRequest?) -> String {
        let folder = (state.directory as NSString).lastPathComponent
        let what: String? = switch request?.kind {
        case .planApproval: "confira antes de começar"
        case .taskFailed: state.orderedTasks.first { $0.id == request?.context["taskId"] }?.title
        case .finalReviewRejected: "revisão final"
        case .testsFailed: "testes"
        case nil: nil
        }
        return [folder.isEmpty ? nil : folder, what].compactMap { $0 }.joined(separator: " · ")
    }

    // MARK: Progress

    private func progress(_ state: OrchestraState) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                mascot(state)
                VStack(alignment: .leading, spacing: 3) {
                    // One line: "Orquestra 4/7" always shows; the agents are truncated (the rows below
                    // list every running task).
                    headline(state)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Theme.textPrimary)
                        .lineLimit(1)
                        .accessibilityLabel(state.islandLine(agentName: name))
                    Text(state.request)
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.textTertiary)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                VStack(alignment: .trailing, spacing: 3) {
                    Text("\(state.progress.done)/\(state.progress.total)")
                        .font(.system(size: 13, design: .monospaced))
                        .foregroundStyle(Theme.accent)
                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        Text(StageClock.text(state.elapsed(now: context.date)))
                            .font(.system(size: 11, design: .monospaced))
                            .monospacedDigit()
                            .foregroundStyle(Theme.textLabel)
                    }
                }
                .fixedSize()
            }
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule().fill(Theme.track)
                    Capsule().fill(Theme.accent)
                        .frame(width: proxy.size.width * CGFloat(state.progress.done) / CGFloat(max(state.progress.total, 1)))
                }
            }
            .frame(height: 3)
            .accessibilityLabel("\(state.progress.done) de \(state.progress.total) tarefas")
            if mode == .orchestraExpanded {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(state.runningTasks) { task in
                        row(task, state: state)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(Color(light: 0xEFEBE3, dark: 0x0E0E11), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
        }
        .opensOrchestraOnClick(viewModel)
    }

    private func row(_ task: ScoreTask, state: OrchestraState) -> some View {
        let item = state.progress(of: task.id)
        // "Claude · Sonnet T5 · $ swift test": the last action of the agent, on one line.
        let action = viewModel.orchestraStage.actionLine(for: task.id, state: state, agentName: name)
        return HStack(spacing: 8) {
            LED(color: Theme.channel(agentId: item.activeAgent ?? item.executor ?? "", catalog: viewModel.catalog), size: 6)
            if let action {
                Text(action)
                    .font(.system(size: 11.5, design: .monospaced))
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1).truncationMode(.tail).help(action)
            } else {
                Text(task.id.uppercased()).font(.system(size: 11, design: .monospaced)).foregroundStyle(Theme.textLabel)
                Text(task.title).font(.system(size: 12)).foregroundStyle(Theme.textSecondary).lineLimit(1)
            }
            Spacer(minLength: 4)
            if item.round > 0 {
                Text("R\(item.round)/\(item.maxRounds)")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(Theme.textLabel)
            }
        }
    }

    @ViewBuilder
    private func headline(_ state: OrchestraState) -> some View {
        let agents = state.phase == .running ? state.islandAgents(agentName: name) : ""
        if agents.isEmpty {
            Text(state.islandLine(agentName: name))
                .truncationMode(.tail)
        } else {
            HStack(spacing: 0) {
                Text(state.islandHeadline)
                    .fixedSize()
                Text(" · \(agents)")
                    .truncationMode(.tail)
                    .help(agents)
            }
        }
    }

    // MARK: Result

    private func result(_ state: OrchestraState) -> some View {
        let outcome = state.outcome ?? .completed
        let stays = IslandMode.resultStays(orchestra: state)
        let good = outcome == .approved || outcome == .completed
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 14) {
                mascot(state)
                IslandTitle(
                    title: "Orquestra · \(outcome.title)",
                    subtitle: "\(state.progress.done)/\(state.progress.total) tarefas · \(StageClock.duration(state.elapsed())) · \(state.request)",
                    titleColor: good ? Theme.successText : Theme.textPrimary
                )
                if !stays {
                    Button("Ver") { viewModel.openOrchestraInWindow() }
                        .islandButton()
                }
            }
            if stays {
                HStack(spacing: 8) {
                    Spacer()
                    Button("Fechar") { viewModel.dismissOrchestraResult() }
                        .islandButton()
                    Button("Abrir orquestra") { viewModel.openOrchestraInWindow() }
                        .islandButton(.primary)
                        .keyboardShortcut(.defaultAction)
                }
            }
        }
        .opensOrchestraOnClick(viewModel)
    }
}
