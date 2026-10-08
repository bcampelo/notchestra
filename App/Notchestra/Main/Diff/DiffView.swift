import AppKit
import NotchestraCore
import SwiftUI

/// Diff of the file picked in "Arquivos alterados", in place of the terminal. Same range as the panel:
/// the whole run (base commit → branch) or the selected round. Follows the system appearance, like the
/// Xcode editor; green and red only for added and removed lines.
struct DiffView: View {
    @Bindable var model: MainWindowModel
    let detail: RunDetail
    let record: RunRecord?
    let path: String

    @State private var loaded: Loaded?

    private struct Loaded {
        let key: LoadKey
        let result: RunChanges.DiffResult
        let rows: DiffRows?
    }

    /// Same reload rule as the files panel: run, round, file and new round commits.
    private struct LoadKey: Hashable {
        let runId: String?
        let round: Int?
        let path: String
        let executorSteps: [Bool]
        let isFinished: Bool
    }

    private var key: LoadKey {
        LoadKey(
            runId: record?.runId, round: model.selectedRound, path: path,
            executorSteps: detail.rounds.map { $0.executor == .succeeded }, isFinished: detail.state.isFinished
        )
    }

    private var name: String { (path as NSString).lastPathComponent }
    private var folder: String { (path as NSString).deletingLastPathComponent }

    var body: some View {
        VStack(spacing: 0) {
            bar
            Divider()
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(Color(nsColor: .textBackgroundColor))
        .task(id: key) {
            guard let record else { return }
            let key = key
            // Keep the previous diff on screen while the next one loads (no flash between rounds).
            let result = await model.diffProvider(record, key.round, key.path)
            let rows: DiffRows? = if case .diff(let diff) = result { DiffRows(diff) } else { nil }
            guard !Task.isCancelled else { return }
            loaded = Loaded(key: key, result: result, rows: rows)
        }
    }

    // MARK: Bar

    private var bar: some View {
        HStack(spacing: 12) {
            Button {
                model.selectedFile = nil
            } label: {
                Label("Terminal", systemImage: "chevron.left")
            }
            .buttonStyle(.borderless)
            .fixedSize()
            .keyboardShortcut(.cancelAction)
            .help("Voltar para o terminal (Esc)")

            Divider().frame(height: 16)

            Image(systemName: "doc.text")
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            // The folder is dropped when it does not fit, instead of showing "…p".
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    fileName
                    if !folder.isEmpty {
                        Text(folder)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .fixedSize()
                    }
                }
                fileName
            }
            .help(path)
            .layoutPriority(1)

            Spacer(minLength: 12)

            // "Todas" matches the timeline card when there is no room for the long form.
            ViewThatFits(in: .horizontal) {
                rangeLabel(model.selectedRound.map { "Rodada \($0)" } ?? "Todas as rodadas")
                rangeLabel(model.selectedRound.map { "Rodada \($0)" } ?? "Todas")
            }
            .help(model.selectedRound == nil ? "Do commit base até o fim da execução" : "Só as mudanças desta rodada")
            if case .diff(let diff) = loaded?.result, !diff.isBinary, !diff.hunks.isEmpty {
                LineCounts(additions: diff.additions, deletions: diff.deletions)
            }
        }
        .padding(.horizontal, 14)
        .frame(height: 38)
        .background(.bar)
    }

    private var fileName: some View {
        Text(name)
            .font(.headline)
            .lineLimit(1)
            .truncationMode(.middle)
    }

    private func rangeLabel(_ text: String) -> some View {
        Text(text)
            .font(.callout)
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .fixedSize()
    }

    // MARK: Content

    @ViewBuilder
    private var content: some View {
        switch loaded?.result {
        case nil:
            ProgressView().controlSize(.small)
        case .diff(let diff) where diff.isBinary:
            DiffMessage(systemImage: "doc.richtext", title: "Arquivo binário", text: "O conteúdo mudou, mas não há linhas para comparar.")
        case .diff(let diff) where diff.hunks.isEmpty:
            DiffMessage(
                systemImage: "equal.circle", title: "Sem diferenças",
                text: model.selectedRound.map { "Este arquivo não mudou na rodada \($0)." } ?? "Este arquivo não mudou desde o commit base."
            )
        case .diff:
            if let rows = loaded?.rows { DiffLinesView(rows: rows) }
        case .notStarted:
            DiffMessage(systemImage: "arrow.triangle.branch", title: "Sem branch", text: "A execução não chegou a criar o branch de trabalho.")
        case .noCommit(let round):
            DiffMessage(
                systemImage: "clock", title: "Sem commit",
                text: detail.state.isActive && round == detail.state.round
                    ? "O diff da rodada \(round) aparece quando o executor terminar."
                    : "A rodada \(round) não tem commit."
            )
        case .unavailable:
            DiffMessage(
                systemImage: "exclamationmark.triangle", title: "Diff indisponível",
                text: "Não foi possível ler o git da pasta. O branch pode ter sido apagado ou a pasta movida."
            )
        }
    }
}

/// The lines, with old and new line numbers, a +/− marker and a tinted background.
/// Lazy, so only the visible rows are built; long lines wrap.
private struct DiffLinesView: View {
    let rows: DiffRows

    @Environment(\.colorScheme) private var colorScheme

    private var numberWidth: CGFloat { CGFloat(rows.numberDigits) * 7.3 + 14 }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(rows.rows) { row in
                    switch row {
                    case .hunk(let id, let range, let context):
                        hunkRow(range: range, context: context, isFirst: id == 0)
                    case .line(_, let line):
                        lineRow(line)
                    }
                }
                if rows.hiddenLines > 0 {
                    Text("Mais \(rows.hiddenLines.formatted(.number.locale(Formatters.locale))) linhas não mostradas. Mostrando as primeiras \(DiffRows.defaultLimit.formatted(.number.locale(Formatters.locale))).")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 14)
                }
            }
            .padding(.bottom, 12)
            .textSelection(.enabled)
        }
        .accessibilityLabel("Diff do arquivo")
    }

    private func hunkRow(range: String, context: String, isFirst: Bool) -> some View {
        HStack(spacing: 10) {
            Text(range)
                .font(DiffStyle.font)
            if !context.isEmpty {
                Text(context)
                    .font(DiffStyle.font)
                    .lineLimit(1)
            }
        }
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.leading, numberWidth * 2 + 8)
        .padding(.vertical, 6)
        .background(Color.primary.opacity(0.045))
        .padding(.top, isFirst ? 0 : 10)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Trecho \(range) \(context)")
    }

    private func lineRow(_ line: FileDiff.Line) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            number(line.oldNumber)
            number(line.newNumber)
            Text(marker(line.kind))
                .font(DiffStyle.font.weight(.semibold))
                .foregroundStyle(markerColor(line.kind))
                .frame(width: 20)
            Text(line.text.isEmpty ? " " : line.text)
                .font(line.kind == .note ? DiffStyle.font.italic() : DiffStyle.font)
                .foregroundStyle(line.kind == .note ? AnyShapeStyle(.secondary) : AnyShapeStyle(.primary))
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.trailing, 16)
        }
        .padding(.vertical, 1.5)
        .background(lineBackground(line.kind))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText(line))
    }

    private func number(_ value: Int?) -> some View {
        Text(value.map(String.init) ?? "")
            .font(DiffStyle.numberFont)
            .foregroundStyle(.tertiary)
            .frame(width: numberWidth, alignment: .trailing)
            .padding(.trailing, 4)
            .textSelection(.disabled)
    }

    private func marker(_ kind: FileDiff.Line.Kind) -> String {
        switch kind {
        case .added: "+"
        case .removed: "−"
        case .context, .note: ""
        }
    }

    private func markerColor(_ kind: FileDiff.Line.Kind) -> Color {
        switch kind {
        case .added: StatusColor.success
        case .removed: StatusColor.failure
        case .context, .note: .secondary
        }
    }

    private func lineBackground(_ kind: FileDiff.Line.Kind) -> Color {
        let strength = colorScheme == .dark ? 0.2 : 0.13
        switch kind {
        case .added: return StatusColor.success.opacity(strength)
        case .removed: return StatusColor.failure.opacity(strength)
        case .context, .note: return .clear
        }
    }

    private func accessibilityText(_ line: FileDiff.Line) -> String {
        switch line.kind {
        case .added: "Adicionada, linha \(line.newNumber ?? 0): \(line.text)"
        case .removed: "Removida, linha \(line.oldNumber ?? 0): \(line.text)"
        case .context: "Linha \(line.newNumber ?? 0): \(line.text)"
        case .note: line.text
        }
    }
}

private enum DiffStyle {
    /// SF Mono, same size as the terminal.
    static let font = Font.system(size: 12, design: .monospaced)
    static let numberFont = Font.system(size: 11, design: .monospaced)
}

/// Centered state when there are no lines to draw.
private struct DiffMessage: View {
    let systemImage: String
    let title: String
    let text: String

    var body: some View {
        ContentUnavailableView {
            Label(title, systemImage: systemImage)
        } description: {
            Text(text)
        }
    }
}
