import NotchestraCore
import SwiftUI

/// The stage (Palco): the orchestra drawn on top (`OrchestraPitView`), the maestro strip, a tile per active task in 2 or 3 columns and the
/// "Concluídas" strip. Click or Enter opens the run of a tile; ⌘1 to ⌘9 focus the tiles.
struct OrchestraStageView: View {
    let state: OrchestraState
    let stage: OrchestraStage
    let catalog: AgentCatalog?
    let agentName: (String) -> String
    let isLive: Bool
    let onOpenRun: (String) -> Void
    let onRespond: (ApprovalRequest, String) -> Void
    /// "Assumir" a task (or go to its session once taken over).
    var onTakeOver: ((String) -> Void)?
    /// The orchestra drawn on top is open (collapsed it is one line).
    @Binding var showsPit: Bool

    @FocusState private var focused: String?
    @State private var width: CGFloat = 900

    var body: some View {
        // Once per second: clocks, the lines per second falling when an agent goes quiet, and the
        // green of a merged tile turning into a chip. Lines arrive through `stage` (at most 10/s).
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let layout = StageLayout(state: state, stage: stage, now: context.date)
            VStack(alignment: .leading, spacing: 14) {
                OrchestraPitView(state: state, stage: stage, catalog: catalog, now: context.date, isOpen: $showsPit)
                MaestroStripView(
                    summary: MaestroSummary(state: state, stage: stage), maestro: state.maestro,
                    elapsed: state.elapsed(now: context.date),
                    pose: MascotPose.of(orchestra: state), lineCount: stage.lineCount,
                    // The maestro stands on the stage while it is open.
                    showsMascot: !showsPit
                )
                if isLive {
                    // Task decisions are on their tiles; the final review's stays here.
                    OrchestraDecisionsPanel(
                        requests: state.pendingApprovals.filter { $0.kind == .finalReviewRejected || $0.kind == .testsFailed },
                        testResult: state.lastTestResult, onRespond: onRespond
                    )
                }
                grid(layout, now: context.date)
                doneStrip(layout)
            }
            .background(shortcuts(layout))
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
    }

    @ViewBuilder
    private func grid(_ layout: StageLayout, now: Date) -> some View {
        if layout.tiles.isEmpty {
            VStack(spacing: 10) {
                MascotView(pose: state.isFinished ? MascotPose.of(orchestra: state) : .listening, width: 64)
                Text(state.isFinished ? "Nenhuma tarefa no palco." : "Nenhuma tarefa ativa agora.")
                    .font(Theme.bodyFont)
                    .foregroundStyle(Theme.textTertiary)
            }
            .frame(maxWidth: .infinity, minHeight: 160)
        } else {
            let columns = StageLayout.columns(width: Double(width))
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(minimum: 0), spacing: 12, alignment: .top), count: columns), spacing: 12) {
                ForEach(Array(layout.tiles.enumerated()), id: \.element.id) { index, tile in
                    let progress = state.progress(of: tile.id)
                    StageTileView(
                        tile: tile, log: stage.log(of: tile.id), now: now, catalog: catalog,
                        request: isLive ? request(for: tile.id) : nil,
                        isFocused: focused == tile.id,
                        terminal: terminalTarget(tile.id, ran: progress.currentRunId != nil),
                        onTakeOver: takeOver(tile.id),
                        onOpen: { open(progress.currentRunId) },
                        onRespond: onRespond
                    )
                    .cascadeItem(index)
                    .focusable()
                    .focusEffectDisabled()
                    .focused($focused, equals: tile.id)
                    .onKeyPress(.return) {
                        guard let runId = progress.currentRunId else { return .ignored }
                        onOpenRun(runId)
                        return .handled
                    }
                }
            }
            .cascadeList(id: 0)
        }
    }

    private func open(_ runId: String?) {
        if let runId { onOpenRun(runId) }
    }

    /// "Assumir" while the live orchestra allows it, "Abrir sessão" once the task is taken over.
    private func takeOver(_ taskId: String) -> (() -> Void)? {
        guard isLive, let onTakeOver,
              state.canTakeOver(taskId) || state.progress(of: taskId).status == .takenOver else { return nil }
        return { onTakeOver(taskId) }
    }

    /// The task's own terminal window, once it has a run.
    private func terminalTarget(_ taskId: String, ran: Bool) -> TaskTerminalTarget? {
        guard ran, let id = state.orchestraId else { return nil }
        return TaskTerminalTarget(orchestraId: id, taskId: taskId)
    }

    private func request(for taskId: String) -> ApprovalRequest? {
        state.pendingApprovals.first { $0.kind == .taskFailed && $0.context["taskId"] == taskId }
    }

    @ViewBuilder
    private func doneStrip(_ layout: StageLayout) -> some View {
        HStack(alignment: .center, spacing: 10) {
            if !layout.done.isEmpty {
                SilkLabel("Concluídas")
                ScrollView(.horizontal) {
                    HStack(spacing: 8) {
                        ForEach(layout.done) { chip in
                            StageChipView(chip: chip) { open(state.progress(of: chip.id).currentRunId) }
                        }
                    }
                    .padding(.vertical, 2)
                }
                .scrollIndicators(.never)
            } else {
                Spacer()
            }
            if !layout.tiles.isEmpty {
                Text("⌘1–⌘\(min(9, layout.tiles.count)) foca um músico · Enter abre o detalhe")
                    .font(Theme.mono)
                    .foregroundStyle(Theme.textLabel)
                    .lineLimit(1)
                    .fixedSize()
            }
        }
    }

    /// ⌘1 to ⌘9: invisible buttons that focus the tiles in stage order.
    private func shortcuts(_ layout: StageLayout) -> some View {
        ZStack {
            ForEach(Array(layout.tiles.prefix(9).enumerated()), id: \.element.id) { index, tile in
                Button("Focar \(tile.task.label)") { focused = tile.id }
                    .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")), modifiers: .command)
            }
        }
        .frame(width: 0, height: 0)
        .opacity(0)
        .accessibilityHidden(true)
    }
}

/// One finished task in "Concluídas": green for merged, grey for skipped or cancelled.
struct StageChipView: View {
    let chip: StageChip
    let onOpen: () -> Void

    @Environment(\.colorScheme) private var scheme

    private var color: Color { chip.status == .merged ? Theme.success : Theme.idle }

    var body: some View {
        Button(action: onOpen) {
            HStack(spacing: 8) {
                Image(systemName: chip.status == .merged ? "checkmark" : "arrow.uturn.forward")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(chip.status == .merged ? Theme.successText : Theme.textTertiary)
                    .accessibilityHidden(true)
                Text("\(chip.task.id.uppercased()) · \(chip.task.role ?? chip.task.title)")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
                Text(detail)
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(Theme.textLabel)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(color.opacity(0.08), in: Capsule())
            .overlay(Capsule().strokeBorder(color.opacity(0.3)))
        }
        .buttonStyle(PressableStyle())
        .hoverLift(radius: 100, color: color)
        .help("\(chip.task.id.uppercased()) · \(chip.task.title)")
    }

    private var detail: String {
        switch chip.status {
        case .merged: chip.commit.map { String($0.prefix(7)) } ?? "sem mudanças"
        case .skipped: "pulada"
        case .cancelled: "cancelada"
        }
    }
}
