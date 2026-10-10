import AppKit
import NotchestraCore
import SwiftUI

/// Detail of one run (live or past), as in `Janela.dc.html`: header, the agent cards with the rounds,
/// and the terminal (or the diff of a file) next to the verdict, changed files and notices. Picking a
/// round filters all of it.
struct RunDetailView: View {
    @Bindable var model: MainWindowModel
    let detail: RunDetail

    private var record: RunRecord? { detail.record ?? model.selectedRecord }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            RunHeaderView(
                detail: detail,
                record: record,
                status: model.status(of: detail),
                canCancel: model.canCancel(detail),
                onCancel: model.cancelLiveRun
            )

            if !detail.rounds.isEmpty || detail.state.isActive {
                RunAgentsStrip(
                    detail: detail, catalog: model.run.catalog, agentName: model.run.agentName,
                    selectedRound: model.selectedRound, onSelect: model.toggleRound,
                    onSelectAll: { model.selectedRound = nil }
                )
            }

            GeometryReader { proxy in
                // The side column is 330 pt on a wide window and gives room to the terminal on a narrow one.
                let side = min(330, max(250, proxy.size.width * 0.36))
                HStack(alignment: .top, spacing: 16) {
                    output
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    ScrollView {
                        VStack(alignment: .leading, spacing: 12) {
                            VerdictPanel(
                                verdict: detail.verdict(round: model.selectedRound),
                                isWaiting: isWaitingForVerdict,
                                isRoundSelected: model.selectedRound != nil
                            )
                            ChangedFilesPanel(model: model, detail: detail, record: record)
                            NoticesPanel(notices: detail.notices(round: model.selectedRound), agentName: model.run.agentName)
                        }
                    }
                    .scrollIndicators(.automatic)
                    .frame(width: side)
                }
            }
        }
        .padding(.horizontal, 28)
        .padding(.top, 22)
        .padding(.bottom, 24)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Theme.window.ignoresSafeArea())
        .navigationTitle(record?.projectName ?? "Execução")
        .navigationSubtitle(model.selectedRound.map { "Rodada \($0)" } ?? "")
    }

    /// The terminal, or the diff of the picked file, on a 16 pt panel. The terminal stays dark in both themes.
    private var output: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.panel, style: .continuous)
        return Group {
            if let path = model.selectedFile {
                // The diff grows from the file picked in the side column (`entrada`).
                DiffView(model: model, detail: detail, record: record, path: path)
                    .entranceTransition(from: .trailing)
            } else {
                TerminalView(
                    controller: model.terminal, detail: detail, round: model.selectedRound, catalog: model.run.catalog,
                    store: model.store
                )
            }
        }
        .themeAnimation(.entrada, value: model.selectedFile)
        .clipShape(shape)
        .overlay(shape.strokeBorder(model.selectedFile == nil ? Theme.terminalBorder : Theme.hairline, lineWidth: 1))
        .themeShadow()
    }

    /// The selected round (or the run) has no verdict yet but may still get one.
    private var isWaitingForVerdict: Bool {
        guard detail.state.isActive else { return false }
        return model.selectedRound == nil || model.selectedRound == detail.state.round
    }
}
