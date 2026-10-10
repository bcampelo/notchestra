import NotchestraCore
import SwiftUI

/// Middle column of "Orquestras": the orchestras, newest first.
struct OrchestraListView: View {
    @Bindable var model: MainWindowModel

    private var orchestras: OrchestraModel { model.orchestras }

    var body: some View {
        VStack(spacing: 0) {
        ListColumnHeader(title: "Orquestras", count: orchestras.records.count) {
            HeaderIconButton(systemImage: "arrow.clockwise", label: "Atualizar", help: "Ler as orquestras de novo (⌘R)") {
                Task { await orchestras.refresh() }
            }
            .keyboardShortcut("r")
        }
        .padding(.horizontal, 18)
        .padding(.top, 18)
        .padding(.bottom, 10)
        Group {
            if orchestras.records.isEmpty && orchestras.hasLoaded {
                ContentUnavailableView {
                    MascotLabel("Nenhuma orquestra ainda")
                } description: {
                    Text("Uma orquestra divide um pedido grande em tarefas para vários agentes, em paralelo.")
                } actions: {
                    Button("Nova orquestra") {
                        model.composer.mode = .orchestra
                        model.compose()
                    }
                    .buttonStyle(.themePrimary)
                }
            } else {
                List(orchestras.records, selection: Binding(
                    get: { orchestras.selectedId },
                    set: { id in
                        model.selectedRunId = nil
                        orchestras.selectedId = id
                    }
                )) { record in
                    OrchestraRow(record: record, state: orchestras.state(of: record.orchestraId), isLive: orchestras.isLive(record.orchestraId))
                        .cascadeItem(orchestras.records.firstIndex { $0.orchestraId == record.orchestraId } ?? 0)
                        .tag(record.orchestraId)
                }
                .listStyle(.inset)
                .themeList()
                .cascadeList(id: 0)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(Theme.list.ignoresSafeArea())
        .navigationTitle("Orquestras")
        .navigationSplitViewColumnWidth(min: 280, ideal: 340, max: 480)
    }
}

/// One orchestra: request, project, progress, result and how long ago.
struct OrchestraRow: View {
    let record: OrchestraRecord
    let state: OrchestraState?
    let isLive: Bool

    private var title: String { state?.phaseTitle ?? record.statusTitle }
    private var symbol: String { state?.phaseSymbol ?? record.statusSymbol }
    private var color: Color { state?.phaseColor ?? record.statusColor }
    private var progress: (done: Int, total: Int) {
        if let state, state.progress.total > 0 { return state.progress }
        return (record.progress.merged, record.progress.total)
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: symbol)
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(color)
                .font(.title3)
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline) {
                    Text(record.requestSummary)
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
                Text(record.projectName)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                HStack(spacing: 6) {
                    Text(title).foregroundStyle(color)
                    if progress.total > 0 {
                        Text("·")
                        Text("\(progress.done)/\(progress.total) tarefas").monospacedDigit()
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(record.requestSummary), \(record.projectName), \(title)")
    }
}
