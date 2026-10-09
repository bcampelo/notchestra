import NotchestraCore
import SwiftUI

/// "Mandar para revisão": side panel next to the session terminal. Changes of the folder, task,
/// criteria and reviewer; then the reviewer's progress and the verdict, in the same panel.
struct SessionReviewPanel: View {
    @Bindable var review: SessionReviewModel
    /// The session process is running, so the feedback can be pasted.
    var canPaste = false
    var onPaste: () -> Void = {}
    let onClose: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                SilkLabel("Revisão")
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Button(action: onClose) {
                    Image(systemName: "xmark")
                }
                .buttonStyle(.borderless)
                .help("Fechar o painel")
                .accessibilityLabel("Fechar o painel de revisão")
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            Rectangle().fill(Theme.hairline).frame(height: 1)
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    switch review.phase {
                    case .editing:
                        ReviewChangesSection(review: review)
                        ReviewTaskSection(review: review)
                        ReviewReviewerSection(review: review)
                    case .reviewing:
                        ReviewProgressSection(review: review)
                    case .done:
                        ReviewResultSection(review: review)
                    }
                }
                .padding(14)
            }
            footer
        }
        .frame(width: 380)
        .background(Theme.window)
    }

    @ViewBuilder
    private var footer: some View {
        VStack(spacing: 0) {
            Rectangle().fill(Theme.hairline).frame(height: 1)
            HStack(spacing: 10) {
                switch review.phase {
                case .editing:
                    Text(review.blockers.first?.message ?? "Roda só o revisor, uma vez.")
                        .font(.callout)
                        .foregroundStyle(Theme.textTertiary)
                        .lineLimit(2)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Button {
                        review.start()
                    } label: {
                        Text("Revisar").padding(.horizontal, 18)
                    }
                    .buttonStyle(.themePrimary)
                    .fixedSize()
                        .disabled(!review.canStart)
                        .checkAnchor("review-start")
                case .reviewing:
                    Spacer()
                    Button(review.state.isCancelling ? "Cancelando…" : "Cancelar", role: .cancel) { review.cancel() }
                        .buttonStyle(.themeDanger)
                        .disabled(review.state.isCancelling)
                case .done:
                    if let verdict = review.verdict, !verdict.approved {
                        Button {
                            onPaste()
                        } label: {
                            Label(review.pasted ? "Colado" : "Colar no terminal", systemImage: review.pasted ? "checkmark" : "text.insert")
                                .padding(.horizontal, 12)
                        }
                        .buttonStyle(.themePrimary)
                        .fixedSize()
                        .disabled(!canPaste)
                        .help(canPaste
                            ? "Escreve o resumo e as issues no terminal da sessão, sem apertar Enter"
                            : "O agente da sessão não está rodando")
                        .checkAnchor("review-paste")
                    }
                    Spacer()
                    Button("Revisar de novo") { review.edit() }
                        .buttonStyle(.themeSecondary)
                        .checkAnchor("review-again")
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
        }
        .background(Theme.card)
    }
}

// MARK: Editing

private struct ReviewChangesSection: View {
    @Bindable var review: SessionReviewModel

    var body: some View {
        DetailPanel(title: "Mudanças", systemImage: "doc.on.doc") {
            Button {
                review.refresh()
            } label: {
                Image(systemName: "arrow.clockwise")
            }
            .buttonStyle(.borderless)
            .help("Ler as mudanças de novo")
            .accessibilityLabel("Ler as mudanças de novo")
        } content: {
            Picker("O que revisar", selection: $review.draft.scopeKind) {
                Text("Não commitadas").tag(ReviewDraft.ScopeKind.uncommitted)
                Text("Commits desde…").tag(ReviewDraft.ScopeKind.commits)
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            if let folder = review.folder {
                if !folder.isRepository {
                    PanelEmptyText("A pasta não é um repositório git com commits.")
                } else if review.draft.scopeKind == .uncommitted {
                    files(folder.changes)
                } else {
                    commits(folder.commits)
                }
            } else {
                ProgressView().controlSize(.small)
            }
        }
    }

    @ViewBuilder
    private func files(_ files: [ChangedFile]) -> some View {
        if files.isEmpty {
            PanelEmptyText("Nenhuma mudança não commitada.")
        } else {
            let totals = RunChanges.totals(files)
            HStack {
                Text(files.count == 1 ? "1 arquivo" : "\(files.count) arquivos")
                    .font(.callout)
                    .foregroundStyle(Theme.textTertiary)
                Spacer()
                LineCounts(additions: totals.additions, deletions: totals.deletions)
            }
            VStack(alignment: .leading, spacing: 4) {
                ForEach(files.prefix(40)) { file in
                    ReviewFileRow(file: file)
                }
                if files.count > 40 {
                    Text("e mais \(files.count - 40)")
                        .font(.caption)
                        .foregroundStyle(Theme.textTertiary)
                }
            }
        }
    }

    @ViewBuilder
    private func commits(_ commits: [CommitSummary]) -> some View {
        if commits.count < 2 {
            PanelEmptyText("O repositório só tem um commit. Use as mudanças não commitadas.")
        } else {
            Picker("Commit base", selection: $review.draft.baseCommit) {
                ForEach(commits.dropFirst()) { commit in
                    Text("\(commit.shortHash)  \(commit.subject)")
                        .lineLimit(1)
                        .tag(Optional(commit.hash))
                }
            }
            .help("Revisa os commits feitos depois deste")
            let after = review.commitsAfterBase
            Text(after.count == 1 ? "1 commit para revisar" : "\(after.count) commits para revisar")
                .font(.callout)
                .foregroundStyle(Theme.textTertiary)
            VStack(alignment: .leading, spacing: 4) {
                ForEach(after.prefix(12)) { commit in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(commit.shortHash)
                            .font(.system(.caption, design: .monospaced))
                            .foregroundStyle(Theme.textTertiary)
                        Text(commit.subject)
                            .font(.callout)
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                }
            }
        }
    }
}

private struct ReviewFileRow: View {
    let file: ChangedFile

    private var symbol: (String, Color) {
        switch file.status {
        case .added: ("A", StatusColor.success)
        case .deleted: ("D", StatusColor.failure)
        case .modified, .other: ("M", StatusColor.warning)
        }
    }

    var body: some View {
        HStack(spacing: 8) {
            Text(symbol.0)
                .font(.system(.caption, design: .monospaced).weight(.semibold))
                .foregroundStyle(symbol.1)
                .frame(width: 12)
            Text(file.path)
                .font(.system(.callout, design: .monospaced))
                .lineLimit(1)
                .truncationMode(.head)
                .help(file.path)
            Spacer(minLength: 6)
            if let additions = file.additions, let deletions = file.deletions {
                LineCounts(additions: additions, deletions: deletions)
            } else {
                Text("binário").font(.caption).foregroundStyle(Theme.textTertiary)
            }
        }
    }
}

private struct ReviewTaskSection: View {
    @Bindable var review: SessionReviewModel

    var body: some View {
        DetailPanel(title: "Tarefa", systemImage: "text.alignleft") {
            VStack(alignment: .leading, spacing: 6) {
                ReviewTextEditor(text: $review.draft.task, minHeight: 90)
                    .checkAnchor("review-task")
                Text("O que o agente devia fazer. Vem preenchida com o que você digitou na sessão.")
                    .font(.caption)
                    .foregroundStyle(Theme.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text("Critérios")
                .font(.subheadline.weight(.medium))
                .padding(.top, 4)
            VStack(alignment: .leading, spacing: 6) {
                ReviewTextEditor(text: $review.draft.criteriaText, minHeight: 54)
                Text("Um por linha. Opcional.")
                    .font(.caption)
                    .foregroundStyle(Theme.textTertiary)
            }
        }
    }
}

private struct ReviewTextEditor: View {
    @Binding var text: String
    let minHeight: CGFloat

    var body: some View {
        TextEditor(text: $text)
            .font(.body)
            .scrollContentBackground(.hidden)
            .padding(6)
            .frame(minHeight: minHeight)
            .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Theme.field))
            .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(Theme.textPrimary.opacity(0.12), lineWidth: 0.5))
    }
}

private struct ReviewReviewerSection: View {
    @Bindable var review: SessionReviewModel

    var body: some View {
        DetailPanel(title: "Revisor", systemImage: "person.2") {
            if let catalog = review.catalog {
                Picker("Revisor", selection: $review.draft.reviewer) {
                    ForEach(catalog.agents) { agent in
                        Text(review.availability[agent.id] == .notFound ? "\(agent.name) · não encontrado" : agent.name)
                            .tag(agent.id)
                    }
                }
                .labelsHidden()
                .fixedSize()
                AgentStatusLine(availability: review.availability[review.draft.reviewer])
                if review.draft.reviewer == review.sessionAgent {
                    Text("É o mesmo agente da sessão.")
                        .font(.caption)
                        .foregroundStyle(Theme.textTertiary)
                }
            } else {
                NoticeBox(systemImage: "exclamationmark.triangle.fill", color: StatusColor.failure, text: "Não foi possível ler agents.json.")
            }
        }
    }
}

// MARK: Running and result

private struct ReviewProgressSection: View {
    let review: SessionReviewModel

    var body: some View {
        DetailPanel(title: "Revisando", systemImage: "hourglass") {
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text(review.state.phase == .starting ? "Verificando a pasta…" : "\(review.reviewerName) está revisando.")
                    .font(.callout)
                Spacer()
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    Text(Formatters.elapsed(review.state.elapsed(at: context.date)))
                        .font(.callout)
                        .foregroundStyle(Theme.textTertiary)
                        .monospacedDigit()
                }
            }
            if !review.state.recentOutput.isEmpty {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(Array(review.state.recentOutput.enumerated()), id: \.offset) { _, line in
                        Text(line)
                            .font(.system(.caption, design: .monospaced))
                            .foregroundStyle(Color(nsColor: TerminalStyle.text))
                            .lineLimit(2)
                    }
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color(nsColor: TerminalStyle.background)))
            }
        }
    }
}

private struct ReviewResultSection: View {
    let review: SessionReviewModel

    var body: some View {
        if let failure = review.failure {
            DetailPanel(title: "Revisão", systemImage: "exclamationmark.triangle") {
                NoticeBox(systemImage: "xmark.octagon.fill", color: StatusColor.failure, text: failure)
            }
        }
        if let verdict = review.state.lastVerdict {
            VerdictPanel(verdict: verdict, isWaiting: false)
            if review.pasted {
                Text("Feedback colado no terminal. Confira e aperte Enter para mandar ao agente.")
                    .font(.callout)
                    .foregroundStyle(Theme.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text("Revisado por \(review.reviewerName) · \(scopeText)")
                .font(.caption)
                .foregroundStyle(Theme.textTertiary)
        }
    }

    private var scopeText: String {
        switch review.draft.scopeKind {
        case .uncommitted: "mudanças não commitadas"
        case .commits: review.commitsAfterBase.count == 1 ? "1 commit" : "\(review.commitsAfterBase.count) commits"
        }
    }
}
