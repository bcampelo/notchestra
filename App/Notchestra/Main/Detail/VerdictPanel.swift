import NotchestraCore
import SwiftUI

/// Verdict of the selected round (or the last one), as in `Janela.dc.html`: "VEREDITO · R1" with
/// APROVADO or REPROVADO, the summary and the issues with their severity.
struct VerdictPanel: View {
    let verdict: RunState.RoundVerdict?
    let isWaiting: Bool
    /// A round is selected in the timeline.
    var isRoundSelected = false

    var body: some View {
        DetailPanel(title: verdict.map { "Veredito · R\($0.round)" } ?? "Veredito") {
            if let verdict {
                let approved = verdict.verdict.approved
                Text(approved ? "APROVADO" : "REPROVADO")
                    .font(.system(size: 11, weight: .semibold))
                    .tracking(11 * 0.08)
                    .foregroundStyle(approved ? Theme.successText : Theme.dangerText)
            }
        } content: {
            if let verdict {
                content(verdict.verdict)
            } else if isWaiting {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    PanelEmptyText("Aguardando o revisor.")
                }
            } else {
                PanelEmptyText(isRoundSelected ? "Sem veredito nesta rodada." : "Nenhum veredito nesta execução.")
            }
        }
    }

    @ViewBuilder
    private func content(_ verdict: Verdict) -> some View {
        Text(verdict.summary)
            .font(.system(size: 13))
            .lineSpacing(Theme.bodyLineSpacing)
            .foregroundStyle(Theme.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
            .textSelection(.enabled)

        if !verdict.issues.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(Array(verdict.issues.enumerated()), id: \.offset) { index, issue in
                    IssueRow(issue: issue)
                        .cascadeItem(index)
                }
            }
            .cascadeList(id: verdict.summary)
        }
    }
}

private struct IssueRow: View {
    let issue: Verdict.Issue

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            SeverityBadge(severity: issue.severity)
            VStack(alignment: .leading, spacing: 2) {
                Text(issue.description)
                    .font(.system(size: 12.5))
                    .foregroundStyle(Theme.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                if let file = issue.file {
                    Text(file)
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(Theme.textLabel)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }
            .textSelection(.enabled)
        }
        .accessibilityElement(children: .combine)
    }
}

/// ALTA in red, MÉDIA in amber, BAIXA in grey: 9.5 pt bold upper case on a tint, 5 pt radius.
struct SeverityBadge: View {
    let severity: Verdict.Severity

    private var color: Color {
        switch severity {
        case .high: Theme.dangerText
        case .medium: Theme.accentText
        case .low: Theme.textTertiary
        }
    }

    private var tint: Color {
        switch severity {
        case .high: Theme.danger
        case .medium: Theme.accent
        case .low: Theme.idle
        }
    }

    private var title: String {
        switch severity {
        case .high: "Alta"
        case .medium: "Média"
        case .low: "Baixa"
        }
    }

    var body: some View {
        Text(title.uppercased())
            .font(.system(size: 9.5, weight: .bold))
            .tracking(9.5 * 0.1)
            .foregroundStyle(color)
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .background(tint.opacity(0.14), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
            .fixedSize()
            .accessibilityLabel("Severidade \(title.lowercased())")
    }
}
