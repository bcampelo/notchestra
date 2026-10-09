import NotchestraCore
import SwiftUI

/// The orchestra in the island: the decision it waits for (with Aprovar and Ver), its progress,
/// or the result.
struct IslandOrchestraView: View {
    let viewModel: RunViewModel
    let mode: IslandMode

    @State private var appeared = false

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

    // MARK: Decision

    private func approval(_ state: OrchestraState) -> some View {
        let request = state.pendingApprovals.first
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: request?.kind == .planApproval ? "music.quarternote.3" : "exclamationmark.triangle.fill")
                    .font(.system(size: 22, weight: .medium))
                    .foregroundStyle(request?.kind == .planApproval ? Color.accentColor : StatusColor.warning)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(state.islandApprovalTitle ?? "A orquestra precisa de você")
                        .font(.headline)
                    Text(request?.kind == .planApproval ? state.request : (request?.detail ?? ""))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .accessibilityElement(children: .combine)
            HStack {
                Spacer()
                Button {
                    viewModel.openOrchestraInWindow()
                } label: {
                    Label("Ver", systemImage: "macwindow")
                }
                .controlSize(.small)
                .help(request?.kind == .planApproval ? "Abrir o plano na janela para conferir e editar" : "Abrir a orquestra na janela")
                .checkAnchor("island-orchestra-view")
                if let request, request.kind == .planApproval {
                    Button {
                        viewModel.onApproveOrchestraPlan?()
                    } label: {
                        Label("Aprovar", systemImage: "checkmark")
                    }
                    .controlSize(.small)
                    .keyboardShortcut(.defaultAction)
                    .help("Aprovar o plano como está e começar")
                    .checkAnchor("island-orchestra-approve")
                } else if let request, let skip = request.option(id: OrchestraApprovals.TaskOption.skip) {
                    Button(skip.label == "Skip task" ? "Pular" : skip.label) {
                        viewModel.onRespondOrchestra?(request, skip.id)
                    }
                    .controlSize(.small)
                    .help("Deixar a tarefa (e as que dependem dela) de fora e seguir")
                    if request.option(id: OrchestraApprovals.TaskOption.retry) != nil {
                        Button("Outro agente") { viewModel.onRespondOrchestra?(request, OrchestraApprovals.TaskOption.retry) }
                            .controlSize(.small)
                            .help("Tentar de novo com outro executor")
                    }
                }
            }
        }
    }

    // MARK: Progress

    private func progress(_ state: OrchestraState) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "music.quarternote.3")
                    .foregroundStyle(.secondary)
                // One line: "Orquestra 4/7" always shows; the agents are truncated (the rows below
                // list every running task).
                headline(state)
                    .font(.headline)
                    .lineLimit(1)
                    .accessibilityLabel(state.islandLine(agentName: name))
                Spacer(minLength: 0)
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    Text(Formatters.elapsed(state.elapsed(now: context.date)))
                        .font(.callout)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .fixedSize()
                }
            }
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.primary.opacity(0.15))
                    Capsule().fill(Color.accentColor)
                        .frame(width: proxy.size.width * CGFloat(state.progress.done) / CGFloat(max(state.progress.total, 1)))
                }
            }
            .frame(height: 4)
            .accessibilityLabel("\(state.progress.done) de \(state.progress.total) tarefas")
            if mode == .orchestraExpanded {
                ForEach(state.runningTasks) { task in
                    let item = state.progress(of: task.id)
                    // "Claude · Sonnet T5 · $ swift test": the last action of the agent, on one line.
                    let action = viewModel.orchestraStage.actionLine(for: task.id, state: state, agentName: name)
                    HStack(spacing: 6) {
                        AgentLED(color: Color(agentId: item.activeAgent ?? item.executor ?? "", catalog: viewModel.catalog), isOn: true, size: 7)
                        if let action {
                            Text(action).font(.callout).lineLimit(1).truncationMode(.tail).help(action)
                        } else {
                            Text(task.id.uppercased()).font(.caption.monospaced()).foregroundStyle(.secondary)
                            Text(task.title).font(.callout).lineLimit(1)
                        }
                        Spacer(minLength: 4)
                        if item.round > 0 {
                            Text("\(item.round)/\(item.maxRounds)").font(.caption).monospacedDigit().foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .opensOrchestraOnClick(viewModel)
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
        return HStack(spacing: 12) {
            Image(systemName: outcome.symbol)
                .font(.system(size: 30, weight: .medium))
                .foregroundStyle(outcome.color)
                .symbolEffect(.bounce, value: appeared)
                .scaleEffect(appeared ? 1 : 0.6)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text("Orquestra · \(outcome.title)").font(.headline)
                Text("\(state.progress.done)/\(state.progress.total) tarefas · \(state.request)")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
        .opensOrchestraOnClick(viewModel)
        .onAppear { withAnimation(.spring(duration: 0.45, bounce: 0.45)) { appeared = true } }
    }
}

/// Compact orchestra next to the notch: the first agent working, and "4/7".
struct IslandOrchestraCompactLeading: View {
    let viewModel: RunViewModel

    var body: some View {
        let state = viewModel.orchestra
        let task = state?.runningTasks.first
        let agent = task.flatMap { state?.progress(of: $0.id).activeAgent ?? state?.progress(of: $0.id).executor }
        Group {
            if let agent {
                AgentBadge(name: viewModel.agentName(agent), size: 20, isWorking: true)
            } else {
                Image(systemName: "music.quarternote.3").font(.system(size: 13)).foregroundStyle(.secondary)
            }
        }
        .frame(height: 20)
        .opensOrchestraOnClick(viewModel)
        .accessibilityLabel(state?.islandLine(agentName: viewModel.agentName) ?? "Orquestra")
    }
}

struct IslandOrchestraCompactTrailing: View {
    let viewModel: RunViewModel

    var body: some View {
        let progress = viewModel.orchestra?.progress ?? (done: 0, total: 0)
        Text("\(progress.done)/\(progress.total)")
            .font(.system(size: 12, weight: .medium))
            .monospacedDigit()
            .foregroundStyle(.secondary)
            .contentTransition(.numericText())
            .fixedSize()
            .opensOrchestraOnClick(viewModel)
    }
}
