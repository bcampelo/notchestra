import AppKit
import NotchestraCore
import SwiftUI

/// Top of the orchestra (`Palco.dc.html`): `PROJETO · ORQUESTRA` with base and branch, the request as
/// the title, the `Palco | Partitura` switch, Pausar and Cancelar. Outside the stage (whose maestro
/// strip has the progress and the clock) a state line follows: pill, progress, time and who plays.
struct OrchestraHeaderView: View {
    let state: OrchestraState
    let catalog: AgentCatalog?
    let agentName: (String) -> String
    /// The orchestra runs in this app (only then it can be paused or cancelled here).
    let isLive: Bool
    let isCancelling: Bool
    let onPause: () -> Void
    let onResume: () -> Void
    let onCancel: () -> Void
    /// Palco | Partitura, when the orchestra has a plan to show.
    var viewMode: Binding<OrchestraViewChoice.Mode>?
    /// The stage shows the progress in its maestro strip: no state line then.
    var showsStateLine = true

    var body: some View {
        HStack(alignment: .top, spacing: 24) {
            VStack(alignment: .leading, spacing: 8) {
                locationLine
                Text(state.request.isEmpty ? "Orquestra" : state.request)
                    .font(.system(size: 24, weight: .bold))
                    .tracking(-0.02 * 24)
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
                    .help(state.request)
                    .accessibilityAddTraits(.isHeader)
                if showsStateLine { stateLine.padding(.top, 2) }
            }
            Spacer(minLength: 12)
            HStack(spacing: 8) {
                if let viewMode { OrchestraViewSwitch(mode: viewMode) }
                actions
            }
            .fixedSize()
        }
    }

    private var projectName: String { URL(fileURLWithPath: state.directory).lastPathComponent }

    /// "SITE-PESSOAL · ORQUESTRA   a3f91c2 → notchestra/orq-0412".
    private var locationLine: some View {
        HStack(spacing: 8) {
            if !state.directory.isEmpty {
                let folder = URL(fileURLWithPath: state.directory, isDirectory: true)
                Button {
                    NSWorkspace.shared.activateFileViewerSelecting([folder])
                } label: {
                    SilkLabel("\(projectName) · orquestra")
                }
                .buttonStyle(.plain)
                .help("\((folder.path as NSString).abbreviatingWithTildeInPath) · mostrar no Finder")
            } else {
                SilkLabel("Orquestra")
            }
            if let branch = state.integrationBranch {
                Text(state.baseCommit.map { "\($0.prefix(7)) → \(branch)" } ?? branch)
                    .font(Theme.mono)
                    .foregroundStyle(Theme.textLabel)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .textSelection(.enabled)
                    .help("Branch de integração. A orquestra nunca toca no main.")
            }
            if let maestro = state.maestro {
                Text("·").foregroundStyle(Theme.ledOff).accessibilityHidden(true)
                Text("maestro \(agentName(maestro))")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.textLabel)
                    .lineLimit(1)
            }
        }
    }

    private var stateLine: some View {
        HStack(spacing: 12) {
            StatePill(
                text: isCancelling ? "Cancelando" : state.phaseTitle, color: state.phaseColor, glows: state.isPlaying
            )
            let progress = state.progress
            if progress.total > 0 {
                Text("\(progress.done)/\(progress.total)")
                    .font(.system(size: 13, design: .monospaced))
                    .foregroundStyle(Theme.textPrimary)
                    .accessibilityLabel("\(progress.done) de \(progress.total) tarefas")
                dot
            }
            TimelineView(.periodic(from: .now, by: 1)) { context in
                let seconds = state.elapsed(now: context.date)
                Text(StageClock.text(seconds))
                    .font(.system(size: 13, design: .monospaced))
                    .foregroundStyle(Theme.textPrimary)
                    .accessibilityLabel("Tempo: \(Formatters.elapsed(seconds))")
            }
            running
        }
    }

    private var dot: some View {
        Text("·").foregroundStyle(Theme.ledOff).accessibilityHidden(true)
    }

    /// "● Kiro · Opus T3  ● Claude · Sonnet revisando T4": who works now, in the channel color.
    @ViewBuilder
    private var running: some View {
        let tasks = state.runningTasks
        if !tasks.isEmpty {
            dot
            HStack(spacing: 12) {
                ForEach(tasks) { task in
                    let progress = state.progress(of: task.id)
                    let agent = progress.activeAgent ?? progress.executor ?? task.executor ?? ""
                    HStack(spacing: 6) {
                        LED(color: Theme.channel(agentId: agent, catalog: catalog), size: 7)
                        Text(state.workingLabel(for: task.id, agentName: agentName) ?? "\(agentName(agent)) \(task.id.uppercased())")
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.textSecondary)
                            .lineLimit(1)
                    }
                    .help("\(task.id.uppercased()) · \(task.title)")
                }
            }
        }
    }

    @ViewBuilder
    private var actions: some View {
        if isLive {
            if state.phase == .running {
                if state.isPaused {
                    Button("Retomar", action: onResume)
                        .buttonStyle(.themeSecondary)
                        .help("Voltar a começar tarefas")
                } else {
                    Button("Pausar", action: onPause)
                        .buttonStyle(.themeSecondary)
                        .help("Não começar tarefas novas. As que estão rodando continuam.")
                }
            }
            Button(role: .cancel, action: onCancel) {
                Text(isCancelling ? "Cancelando…" : "Cancelar")
            }
            .buttonStyle(.themeDanger)
            .disabled(isCancelling)
            .help("Parar tudo. Os agentes são encerrados e os branches ficam para você conferir.")
        }
    }
}

/// `Palco | Partitura` of the canvas: a `panel` track with a hairline, the picked view on `control`.
struct OrchestraViewSwitch: View {
    @Binding var mode: OrchestraViewChoice.Mode

    /// The picked background slides between the two items with `resposta`.
    @Namespace private var track

    var body: some View {
        HStack(spacing: 0) {
            item("Palco", .stage)
            item("Partitura", .score)
        }
        .padding(3)
        .themeAnimation(.resposta, value: mode)
        .background(Theme.panel, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 1))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Vista")
        .help("Palco: cada agente trabalhando. Partitura: o plano com as dependências.")
    }

    private func item(_ title: String, _ value: OrchestraViewChoice.Mode) -> some View {
        let selected = mode == value
        return Button {
            mode = value
        } label: {
            Text(title)
                .font(.system(size: 12, weight: selected ? .semibold : .regular))
                .foregroundStyle(selected ? Theme.textPrimary : Theme.textTertiary)
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
                .background {
                    if selected {
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(Theme.control)
                            .matchedGeometryEffect(id: "picked", in: track)
                    }
                }
                .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        }
        .buttonStyle(PressableStyle())
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
