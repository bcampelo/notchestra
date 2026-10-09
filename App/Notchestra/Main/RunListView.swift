import NotchestraCore
import SwiftUI

/// Middle column: runs of the selected sidebar item.
struct RunListView: View {
    @Bindable var model: MainWindowModel

    var body: some View {
        Group {
            if model.listedRuns.isEmpty && model.hasLoaded {
                emptyState
            } else {
                List(model.listedRuns, id: \.runId, selection: $model.selectedRunId) { record in
                    RunRow(
                        record: record,
                        status: model.status(of: record),
                        rounds: model.rounds(of: record),
                        origin: model.origin(of: record),
                        agentName: model.run.agentName
                    )
                    .tag(record.runId)
                }
                .listStyle(.inset)
            }
        }
        .navigationTitle(model.listTitle)
        .navigationSplitViewColumnWidth(min: 280, ideal: 340, max: 480)
        .toolbar {
            ToolbarItem {
                Button {
                    Task { await model.refresh() }
                } label: {
                    Label("Atualizar", systemImage: "arrow.clockwise")
                }
                .help("Ler o histórico de novo (⌘R)")
                .keyboardShortcut("r")
            }
        }
    }

    @ViewBuilder
    private var emptyState: some View {
        switch model.sidebarSelection {
        case .running:
            ContentUnavailableView {
                Label("Nada em andamento", systemImage: "play.circle")
            } description: {
                Text("Execuções que estão rodando aparecem aqui.")
            } actions: {
                Button("Nova execução") { model.compose() }
            }
        default:
            ContentUnavailableView {
                Label("Nenhuma execução ainda", systemImage: "clock")
            } description: {
                Text("O histórico fica em ~/Library/Application Support/Notchestra/runs.")
            } actions: {
                Button("Nova execução") { model.compose() }
            }
        }
    }
}

/// One run: task, project, agents, rounds, result and how long ago.
struct RunRow: View {
    let record: RunRecord
    let status: RunHistory.Status
    let rounds: Int
    /// Project, plus orchestra and task for an orchestra task.
    let origin: String
    let agentName: (String) -> String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            StatusIcon(status: status)
                .font(.title3)
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline) {
                    Text(record.taskSummary)
                        .font(.body.weight(.medium))
                        .lineLimit(2)
                    Spacer(minLength: 8)
                    TimelineView(.periodic(from: .now, by: 30)) { context in
                        Text(Formatters.relative(record.startedAt, now: context.date))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                }
                Text(origin)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                HStack(spacing: 6) {
                    Text("\(agentName(record.config.executor)) → \(agentName(record.config.reviewer))")
                        .lineLimit(1)
                    Text("·")
                    Text("\(rounds)/\(record.config.maxRounds) rodadas")
                        .monospacedDigit()
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(record.taskSummary), \(origin), \(status.title)")
    }
}
