import NotchestraCore
import SwiftUI

/// End of the run (`Notch.dc.html`, states 4 and 5). Approved: the mascot in bravo, the round and
/// the time, "Ver diff"; hidden by `RunViewModel` after a few seconds. Without approval or failed:
/// the mascot off key and the last verdict, staying until the user opens or closes it. Cancelled:
/// the mascot at rest, hidden like the approved one.
struct RunResultView: View {
    let viewModel: RunViewModel


    private var state: RunState { viewModel.state }

    var body: some View {
        Group {
            if IslandMode.resultStays(run: state) {
                VStack(alignment: .leading, spacing: 12) {
                    summary
                    HStack(spacing: 8) {
                        Spacer()
                        Button("Fechar") { viewModel.dismissResult() }
                            .islandButton()
                            .help("Esconde a ilha. A execução continua na janela.")
                        Button("Abrir execução") { viewModel.openInWindow() }
                            .islandButton(.primary)
                            .keyboardShortcut(.defaultAction)
                            .help("Abre a execução com o veredito e o terminal")
                    }
                }
            } else {
                HStack(spacing: 14) {
                    summary
                    if state.tone == .success {
                        Button("Ver diff") { viewModel.openInWindow() }
                            .islandButton()
                            .help("Abre a execução com os arquivos alterados")
                    }
                }
                .opensWindowOnClick(viewModel)
            }
        }
    }

    private var summary: some View {
        HStack(spacing: 14) {
            MascotView(pose: MascotPose.of(run: state))
            IslandTitle(title: title, subtitle: subtitle, titleColor: state.tone == .success ? Theme.successText : Theme.textPrimary)
        }
        .contentShape(Rectangle())
    }

    /// "Aprovado na rodada 2", "3 rodadas sem aprovação", "O revisor falhou".
    private var title: String {
        switch state.outcome {
        case .approved: "Aprovado na rodada \(state.round)"
        case .maxRoundsReached: "\(state.maxRounds) rodadas sem aprovação"
        default: state.resultTitle
        }
    }

    /// "Validação do cadastro · 6m 03s" when approved, "Último veredito · …" without approval.
    private var subtitle: String? {
        switch state.outcome {
        case .approved:
            let time = StageClock.duration(state.elapsed())
            return [viewModel.detail.record?.config.task, time].compactMap { $0 }.joined(separator: " · ")
        case .maxRoundsReached:
            guard let verdict = state.lastVerdict?.verdict else { return state.resultSubtitle }
            return "Último veredito · \(verdict.summary)"
        default:
            return state.resultSubtitle
        }
    }
}

extension RunState.Tone {
    var color: Color {
        switch self {
        case .success: Theme.success
        case .failure: Theme.danger
        case .neutral: Theme.idle
        }
    }
}
