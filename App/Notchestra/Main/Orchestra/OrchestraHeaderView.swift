import AppKit
import NotchestraCore
import SwiftUI

/// Top of the score: request, folder and branch, status, progress ("4/7"), tasks running now with
/// their agent, elapsed time, Pausar and Cancelar.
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

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 16) {
                Text(state.request.isEmpty ? "Orquestra" : state.request)
                    .font(.title2.weight(.semibold))
                    .lineLimit(2)
                    .textSelection(.enabled)
                    .help(state.request)
                Spacer(minLength: 12)
                if let viewMode {
                    Picker("Vista", selection: viewMode) {
                        Text("Palco").tag(OrchestraViewChoice.Mode.stage)
                        Text("Partitura").tag(OrchestraViewChoice.Mode.score)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .fixedSize()
                    .help("Palco: cada agente trabalhando. Partitura: o plano com as dependências.")
                }
                actions
            }

            HStack(spacing: 6) {
                if !state.directory.isEmpty {
                    let folder = URL(fileURLWithPath: state.directory, isDirectory: true)
                    Button {
                        NSWorkspace.shared.activateFileViewerSelecting([folder])
                    } label: {
                        Label((folder.path as NSString).abbreviatingWithTildeInPath, systemImage: "folder")
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    .buttonStyle(.link)
                    .help("Mostrar no Finder")
                }
                if let branch = state.integrationBranch {
                    Text("·").foregroundStyle(.tertiary)
                    Label(branch, systemImage: "arrow.triangle.branch")
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .textSelection(.enabled)
                }
                if let maestro = state.maestro {
                    Text("·").foregroundStyle(.tertiary)
                    Label("Maestro \(agentName(maestro))", systemImage: "wand.and.stars")
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .font(.callout)

            HStack(spacing: 14) {
                Label(isCancelling ? "Cancelando" : state.phaseTitle, systemImage: state.phaseSymbol)
                    .font(.callout.weight(.medium))
                    .foregroundStyle(state.phaseColor)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(state.phaseColor.opacity(0.14), in: Capsule())
                let progress = state.progress
                if progress.total > 0 {
                    HStack(spacing: 8) {
                        ProgressView(value: Double(progress.done), total: Double(progress.total))
                            .frame(width: 90)
                        Text("\(progress.done)/\(progress.total)")
                            .monospacedDigit()
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(progress.done) de \(progress.total) tarefas")
                }
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    Label(Formatters.elapsed(state.elapsed(now: context.date)), systemImage: "clock")
                        .monospacedDigit()
                }
                running
            }
            .font(.callout)
            .foregroundStyle(.secondary)
            .labelStyle(.titleAndIcon)
        }
    }

    /// "Kiro · Opus T3 · Claude · Sonnet revisando T4": who works now, and on what.
    @ViewBuilder
    private var running: some View {
        let tasks = state.runningTasks
        if !tasks.isEmpty {
            HStack(spacing: 10) {
                ForEach(tasks) { task in
                    let progress = state.progress(of: task.id)
                    let agent = progress.activeAgent ?? progress.executor ?? task.executor ?? ""
                    HStack(spacing: 5) {
                        AgentLED(color: Color(agentId: agent, catalog: catalog), isOn: true, size: 7)
                        Text(state.workingLabel(for: task.id, agentName: agentName) ?? "\(agentName(agent)) \(task.id.uppercased())")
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
            HStack(spacing: 8) {
                if state.phase == .running {
                    if state.isPaused {
                        Button(action: onResume) {
                            Label("Retomar", systemImage: "play.fill")
                        }
                        .help("Voltar a começar tarefas")
                    } else {
                        Button(action: onPause) {
                            Label("Pausar", systemImage: "pause.fill")
                        }
                        .help("Não começar tarefas novas. As que estão rodando continuam.")
                    }
                }
                Button(role: .cancel, action: onCancel) {
                    Label(isCancelling ? "Cancelando…" : "Cancelar", systemImage: "stop.fill")
                }
                .disabled(isCancelling)
                .help("Parar tudo. Os agentes são encerrados e os branches ficam para você conferir.")
            }
            .controlSize(.regular)
            .fixedSize()
        }
    }
}
