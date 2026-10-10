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
                VStack(alignment: .leading, spacing: 3) {
                    ForEach(files) { file in
                        ChangedFileRow(file: file, isSelected: model.selectedFile == file.path) {
                            model.toggleFile(file.path)
                        }
                    }
                }
                .padding(.horizontal, -6)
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
            Self.pendingLoads += 1
            defer { Self.pendingLoads -= 1 }
            result = await model.changesProvider(record, model.selectedRound)
        }
    }

    /// Loads in flight, so the snapshots wait for the files instead of capturing the spinner.
    @MainActor static var pendingLoads = 0
}

/// One file; clicking it opens its diff in place of the terminal (clicking again closes it).
private struct ChangedFileRow: View {
    let file: ChangedFile
    let isSelected: Bool
    let action: () -> Void

    @State private var isHovered = false

    private var name: String { (file.path as NSString).lastPathComponent }
    private var folder: String { (file.path as NSString).deletingLastPathComponent }

    var body: some View {
        Button(action: action) { label }
            .buttonStyle(.plain)
            .onHover { isHovered = $0 }
            .help(isSelected ? "Fechar o diff de \(file.path)" : "Ver o diff de \(file.path)")
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(file.path), \(statusTitle)")
            .accessibilityValue(file.isBinary ? "binário" : "\(file.additions ?? 0) linhas adicionadas, \(file.deletions ?? 0) removidas")
            .accessibilityHint(isSelected ? "Fecha o diff" : "Abre o diff do arquivo")
            .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }

    private var label: some View {
        HStack(spacing: 8) {
            HStack(spacing: 6) {
                Text(name)
                    .font(.system(size: 12.5, design: .monospaced))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .layoutPriority(1)
                if !folder.isEmpty {
                    Text(folder)
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(Theme.textLabel)
                        .lineLimit(1)
                        .truncationMode(.head)
                }
                if file.status == .added || file.status == .deleted {
                    Text(file.status == .added ? "novo" : "apagado")
                        .font(.system(size: 9.5, weight: .semibold))
                        .fixedSize()
                        .foregroundStyle(file.status == .added ? Theme.successText : Theme.dangerText)
                }
            }
            Spacer(minLength: 8)
            if file.isBinary {
                Text("binário")
                    .font(Theme.mono)
                    .foregroundStyle(Theme.textLabel)
            } else {
                LineCounts(additions: file.additions ?? 0, deletions: file.deletions ?? 0)
                ChangeBlocks(additions: file.additions ?? 0, deletions: file.deletions ?? 0)
            }
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 4)
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(isSelected ? Theme.selection : Theme.textPrimary.opacity(isHovered ? 0.05 : 0))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .strokeBorder(isSelected ? Theme.accent.opacity(0.5) : .clear, lineWidth: 1)
        )
        .themeAnimation(.resposta, value: isSelected)
        .themeAnimation(.resposta, value: isHovered)
        .contentShape(Rectangle())
    }

    private var statusTitle: String {
        switch file.status {
        case .added: "Adicionado"
        case .deleted: "Removido"
        case .modified, .other: "Modificado"
        }
    }
}

/// "+12 −3", green and red in SF Mono; a side without lines is grey.
struct LineCounts: View {
    let additions: Int
    let deletions: Int

    var body: some View {
        HStack(spacing: 6) {
            Text("+\(additions)").foregroundStyle(additions > 0 ? Theme.successText : Theme.textLabel)
            Text("−\(deletions)").foregroundStyle(deletions > 0 ? Theme.dangerText : Theme.textLabel)
        }
        .font(.system(size: 11, design: .monospaced))
        .fixedSize()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(additions) linhas adicionadas, \(deletions) removidas")
    }
}

/// The 5×8 pt blocks of `ChangeBar`: green added, red removed, the rest on the track.
struct ChangeBlocks: View {
    let additions: Int
    let deletions: Int

    var body: some View {
        HStack(spacing: 2) {
            ForEach(Array(ChangeBar.blocks(additions: additions, deletions: deletions).enumerated()), id: \.offset) { _, block in
                RoundedRectangle(cornerRadius: 1, style: .continuous)
                    .fill(color(block))
                    .frame(width: 5, height: 8)
            }
        }
        .accessibilityHidden(true)
    }

    private func color(_ block: ChangeBar.Block) -> Color {
        switch block {
        case .added: Theme.success
        case .removed: Theme.danger
        case .empty: Theme.track
        }
    }
}
