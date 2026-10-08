import AppKit
import NotchestraCore
import SwiftUI

/// Detail of one run (live or past): header, round timeline, and the main area with the terminal on the
/// left and the verdict, changed files and notices on the right. Selecting a round filters all of it.
struct RunDetailView: View {
    @Bindable var model: MainWindowModel
    let detail: RunDetail

    private var record: RunRecord? { detail.record ?? model.selectedRecord }

    var body: some View {
        VStack(spacing: 0) {
            RunHeaderView(
                detail: detail,
                record: record,
                status: model.status(of: detail),
                canCancel: model.canCancel(detail),
                onCancel: model.cancelLiveRun
            )
            .padding(.horizontal, 28)
            .padding(.top, 22)
            .padding(.bottom, 18)

            if !detail.rounds.isEmpty {
                RoundTimelineView(
                    rounds: detail.rounds,
                    maxRounds: detail.maxRounds,
                    executor: model.run.agentName(record?.config.executor ?? ""),
                    reviewer: model.run.agentName(record?.config.reviewer ?? ""),
                    selection: model.selectedRound,
                    onSelect: model.toggleRound,
                    onSelectAll: { model.selectedRound = nil }
                )
                .padding(.bottom, 16)
            }

            Divider()

            HSplitView {
                TerminalPlaceholder(lineCount: lineCount)
                    .frame(minWidth: 320, maxWidth: .infinity, maxHeight: .infinity)
                    .layoutPriority(1)

                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        VerdictPanel(
                            verdict: detail.verdict(round: model.selectedRound),
                            isWaiting: isWaitingForVerdict,
                            isRoundSelected: model.selectedRound != nil
                        )
                        ChangedFilesPanel(model: model, detail: detail, record: record)
                        NoticesPanel(notices: detail.notices(round: model.selectedRound), agentName: model.run.agentName)
                    }
                    .padding(20)
                }
                .frame(minWidth: 320, idealWidth: 400, maxWidth: 560, maxHeight: .infinity)
                .background(.background)
            }
        }
        .navigationTitle(record?.projectName ?? "Execução")
        .navigationSubtitle(model.selectedRound.map { "Rodada \($0)" } ?? "")
    }

    private var lineCount: Int {
        detail.transcript.segments(round: model.selectedRound).reduce(0) { $0 + $1.lines.count }
    }

    /// The selected round (or the run) has no verdict yet but may still get one.
    private var isWaitingForVerdict: Bool {
        guard detail.state.isActive else { return false }
        return model.selectedRound == nil || model.selectedRound == detail.state.round
    }
}

/// Left side until the live terminal arrives: shows how much output is recorded.
struct TerminalPlaceholder: View {
    let lineCount: Int

    var body: some View {
        ZStack {
            Color(nsColor: NSColor(white: 0.11, alpha: 1))
            VStack(spacing: 8) {
                Image(systemName: "terminal")
                    .font(.system(size: 28, weight: .light))
                Text(lineCount == 1 ? "1 linha registrada" : "\(lineCount) linhas registradas")
                    .font(.system(.body, design: .monospaced))
            }
            .foregroundStyle(Color.white.opacity(0.45))
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Saída dos agentes, \(lineCount) linhas")
    }
}
