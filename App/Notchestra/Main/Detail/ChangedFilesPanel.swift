import NotchestraCore
import SwiftUI

/// Files changed since the base commit (whole run) or in the selected round, with +/- counts.
struct ChangedFilesPanel: View {
    let model: MainWindowModel
    let detail: RunDetail
    let record: RunRecord?

    @State private var result: RunChanges.Result?

    /// Reloads when the run, the round or the round commits change (a live round gets committed
    /// after the executor finishes).
    private struct LoadKey: Hashable {
        let runId: String?
        let round: Int?
        let base: String?
        let executorSteps: [Bool]
        let isFinished: Bool
    }

    private var key: LoadKey {
        LoadKey(
            runId: record?.runId, round: model.selectedRound, base: record?.baseCommit,
            executorSteps: detail.rounds.map { $0.executor == .succeeded }, isFinished: detail.state.isFinished
        )
    }

    var body: some View {
        DetailPanel(title: "Arquivos alterados", systemImage: "doc.on.doc") {
            if case .files(let files) = result, !files.isEmpty {
                let totals = RunChanges.totals(files)
                LineCounts(additions: totals.additions, deletions: totals.deletions)
            }
        } content: {
            switch result {
            case nil:
                ProgressView().controlSize(.small)
            case .files(let files) where files.isEmpty:
                PanelEmptyText(model.selectedRound == nil ? "Nenhum arquivo alterado desde o commit base." : "Nenhum arquivo alterado nesta rodada.")
            case .files(let files):
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(files) { file in
                        ChangedFileRow(file: file)
                    }
                }
            case .notStarted:
                PanelEmptyText("A execução não chegou a criar o branch de trabalho.")
            case .noCommit(let round):
                PanelEmptyText(detail.state.isActive && round == detail.state.round
                    ? "As mudanças da rodada \(round) aparecem quando o executor terminar."
                    : "A rodada \(round) não tem commit.")
            case .unavailable:
                PanelEmptyText("Não foi possível ler o git da pasta. O branch pode ter sido apagado ou a pasta movida.")
            }
        }
        .task(id: key) {
            guard let record else { return }
            result = await model.changesProvider(record, model.selectedRound)
        }
    }
}

private struct ChangedFileRow: View {
    let file: ChangedFile

    private var name: String { (file.path as NSString).lastPathComponent }
    private var folder: String { (file.path as NSString).deletingLastPathComponent }

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: symbol)
                .foregroundStyle(.secondary)
                .frame(width: 16)
                .help(statusTitle)
            HStack(spacing: 4) {
                Text(name)
                    .lineLimit(1)
                    .layoutPriority(1)
                if !folder.isEmpty {
                    Text(folder)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.head)
                }
            }
            .font(.callout)
            Spacer(minLength: 8)
            if file.isBinary {
                Text("binário")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                LineCounts(additions: file.additions ?? 0, deletions: file.deletions ?? 0)
            }
        }
        .help(file.path)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(file.path), \(statusTitle)")
    }

    private var symbol: String {
        switch file.status {
        case .added: "plus.square"
        case .deleted: "minus.square"
        case .modified, .other: "pencil.line"
        }
    }

    private var statusTitle: String {
        switch file.status {
        case .added: "Adicionado"
        case .deleted: "Removido"
        case .modified, .other: "Modificado"
        }
    }
}

/// "+12 −3", green and red.
struct LineCounts: View {
    let additions: Int
    let deletions: Int

    var body: some View {
        HStack(spacing: 6) {
            Text("+\(additions)").foregroundStyle(StatusColor.success)
            Text("−\(deletions)").foregroundStyle(StatusColor.failure)
        }
        .font(.system(.caption, design: .monospaced).weight(.medium))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(additions) linhas adicionadas, \(deletions) removidas")
    }
}
