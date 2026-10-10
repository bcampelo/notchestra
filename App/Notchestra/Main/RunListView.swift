import NotchestraCore
import SwiftUI

/// Middle column (`Janela.dc.html`): the title with the count, the filter chips and one card per run
/// on the MASTER `list` color.
struct RunListView: View {
    @Bindable var model: MainWindowModel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            if model.listedRuns.isEmpty && model.hasLoaded {
                emptyState
            } else {
                ScrollView {
                    LazyVStack(spacing: 4) {
                        ForEach(Array(model.listedRuns.enumerated()), id: \.element.runId) { index, record in
                            RunRow(
                                record: record,
                                status: model.status(of: record),
                                rounds: model.rounds(of: record),
                                origin: model.origin(of: record),
                                catalog: model.run.catalog,
                                agentName: model.run.agentName,
                                isSelected: model.selectedRunId == record.runId,
                                elapsed: record.runId == model.liveRunId ? { model.run.state.elapsed(at: $0) } : nil,
                                action: { model.selectedRunId = record.runId }
                            )
                            .cascadeItem(index)
                        }
                    }
                    .cascadeList(id: ListCascadeKey(section: model.sidebarSelection, filter: model.listFilter))
                    .padding(.horizontal, 10)
                    .padding(.bottom, 12)
                }
                // ↑ and ↓ move the selection, as in the system list this replaced.
                .focusable()
                .focusEffectDisabled()
                .onKeyPress(.upArrow) { model.selectAdjacentRun(-1) ? .handled : .ignored }
                .onKeyPress(.downArrow) { model.selectAdjacentRun(1) ? .handled : .ignored }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Theme.list.ignoresSafeArea())
        .navigationTitle(model.listTitle)
        .navigationSplitViewColumnWidth(min: 290, ideal: 360, max: 480)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 12) {
            ListColumnHeader(title: model.listTitle, count: model.listedRuns.count) {
                HeaderIconButton(systemImage: "arrow.clockwise", label: "Atualizar", help: "Ler o histórico de novo (⌘R)") {
                    Task { await model.refresh() }
                }
                .keyboardShortcut("r")
            }
            HStack(spacing: 6) {
                ForEach(RunListFilter.allCases) { filter in
                    FilterChip(title: filter.title, isSelected: model.listFilter == filter) {
                        model.listFilter = filter
                    }
                }
            }
        }
        .padding(.horizontal, 18)
        .padding(.top, 18)
        .padding(.bottom, 12)
    }

    @ViewBuilder
    private var emptyState: some View {
        Group {
            if model.listFilter != .all {
                ContentUnavailableView {
                    Label("Nada em \(model.listFilter.title)", systemImage: "line.3.horizontal.decrease.circle")
                } description: {
                    Text("Nenhuma execução desta lista tem esse estado.")
                } actions: {
                    Button("Mostrar todas") { model.listFilter = .all }
                        .buttonStyle(.themeSecondary)
                }
            } else if model.sidebarSelection == .running {
                ContentUnavailableView {
                    MascotLabel("Nada em andamento")
                } description: {
                    Text("Execuções que estão rodando aparecem aqui.")
                } actions: {
                    Button("Nova execução") { model.compose() }
                        .buttonStyle(.themePrimary)
                }
            } else {
                ContentUnavailableView {
                    MascotLabel("Nenhuma execução ainda")
                } description: {
                    Text("O histórico fica em ~/Library/Application Support/Notchestra/runs.")
                } actions: {
                    Button("Nova execução") { model.compose() }
                        .buttonStyle(.themePrimary)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// What the run list shows: a new section or filter cascades its cards again.
private struct ListCascadeKey: Equatable {
    let section: MainWindowModel.SidebarItem?
    let filter: RunListFilter
}

extension RunListFilter {
    var title: String {
        switch self {
        case .all: "Todas"
        case .running: "Rodando"
        case .approved: "Aprovadas"
        case .failed: "Falhas"
        }
    }
}

/// One run (`Janela.dc.html`): LED in the state color, the task, the time (a clock while it runs),
/// the project with `EXECUTOR → REVISOR` in their channel colors, and the round pips.
struct RunRow: View {
    let record: RunRecord
    let status: RunHistory.Status
    let rounds: Int
    /// Project, plus orchestra and task for an orchestra task.
    let origin: String
    let catalog: AgentCatalog?
    let agentName: (String) -> String
    let isSelected: Bool
    /// Clock of the live run; nil shows how long ago it started.
    var elapsed: ((Date) -> TimeInterval)?
    let action: () -> Void

    @State private var isHovered = false

    private var isRunning: Bool { status == .running }

    var body: some View {
        Button(action: action) {
            HStack(alignment: .top, spacing: 12) {
                Group {
                    if isRunning {
                        LED(color: status.pillColor, size: 8)
                    } else {
                        Circle().fill(status.pillColor).frame(width: 8, height: 8).accessibilityHidden(true)
                    }
                }
                .padding(.top, 5)
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(record.taskSummary)
                            .font(.system(size: 13.5, weight: isSelected || isRunning ? .semibold : .medium))
                            .foregroundStyle(isSelected || isRunning ? Theme.textPrimary : Theme.textSecondary)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 8)
                        time
                    }
                    agents
                    RoundPips(pips: RoundPip.run(status: status, rounds: rounds, maxRounds: record.config.maxRounds))
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
                    .fill(isSelected ? Theme.panel : Theme.textPrimary.opacity(isHovered ? 0.035 : 0))
            )
            .overlay(
                RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
                    .strokeBorder(isSelected ? Theme.accent.opacity(0.4) : .clear, lineWidth: 1)
            )
            .modifier(SelectedShadow(isOn: isSelected))
            .themeAnimation(.resposta, value: isSelected)
            .contentShape(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
        }
        .buttonStyle(PressableStyle())
        .onHover { isHovered = $0 }
        .hoverLift(isEnabled: !isSelected)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(record.taskSummary), \(origin), \(status.title)")
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }

    @ViewBuilder
    private var time: some View {
        if let elapsed, isRunning {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                Text(StageClock.text(elapsed(context.date)))
                    .font(Theme.mono)
                    .foregroundStyle(Theme.accentText)
            }
        } else {
            TimelineView(.periodic(from: .now, by: 30)) { context in
                Text(Formatters.relative(record.startedAt, now: context.date))
                    .font(.system(size: 11))
                    .foregroundStyle(isRunning ? Theme.accentText : Theme.textLabel)
                    .lineLimit(1)
            }
            .fixedSize()
        }
    }

    private var agents: some View {
        HStack(spacing: 8) {
            // The agents keep their width; a long origin (an orchestra task) is the one cut.
            Text(origin)
                .lineLimit(1)
                .truncationMode(.tail)
            Text("·").foregroundStyle(Theme.ledOff)
            Group {
                if case .finished(.cancelled) = status {
                    Text("cancelada")
                } else {
                    HStack(spacing: 8) {
                        SilkLabel(agentName(record.config.executor), color: Theme.channelText(agentId: record.config.executor, catalog: catalog), size: 9.5)
                        Text("→").foregroundStyle(Theme.idle)
                        SilkLabel(agentName(record.config.reviewer), color: Theme.channelText(agentId: record.config.reviewer, catalog: catalog), size: 9.5)
                    }
                }
            }
            .fixedSize()
            .layoutPriority(1)
        }
        .font(.system(size: 11.5))
        .foregroundStyle(Theme.textTertiary)
    }
}

/// The light theme's soft shadow under the picked card.
private struct SelectedShadow: ViewModifier {
    let isOn: Bool
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        content.shadow(color: isOn && scheme == .light ? Color(hex: 0x281E14, opacity: 0.06) : .clear, radius: 1.5, y: 1)
    }
}
