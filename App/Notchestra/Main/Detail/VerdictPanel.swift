import NotchestraCore
import SwiftUI

/// Verdict of the selected round (or the last one): approved or rejected, summary and issues.
struct VerdictPanel: View {
    let verdict: RunState.RoundVerdict?
    let isWaiting: Bool
    /// A round is selected in the timeline.
    var isRoundSelected = false

    var body: some View {
        DetailPanel(title: "Veredito", systemImage: "checklist") {
            if let verdict {
                Text("Rodada \(verdict.round)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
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
        let color = verdict.approved ? StatusColor.success : StatusColor.failure
        Label(verdict.approved ? "Aprovado" : "Reprovado", systemImage: verdict.approved ? "checkmark.seal.fill" : "xmark.seal.fill")
            .font(.title3.weight(.semibold))
            .foregroundStyle(color)
            .symbolRenderingMode(.hierarchical)

        Text(verdict.summary)
            .font(.body)
            .fixedSize(horizontal: false, vertical: true)
            .textSelection(.enabled)

        if !verdict.issues.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(Array(verdict.issues.enumerated()), id: \.offset) { _, issue in
                    IssueRow(issue: issue)
                }
            }
            .padding(.top, 4)
        }
    }
}

private struct IssueRow: View {
    let issue: Verdict.Issue

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            SeverityBadge(severity: issue.severity)
            VStack(alignment: .leading, spacing: 3) {
                Text(issue.description)
                    .font(.callout)
                    .fixedSize(horizontal: false, vertical: true)
                if let file = issue.file {
                    Text(file)
                        .font(.system(.caption, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }
            .textSelection(.enabled)
        }
        .accessibilityElement(children: .combine)
    }
}

/// High is red, medium orange, low neutral.
struct SeverityBadge: View {
    let severity: Verdict.Severity

    private var color: Color {
        switch severity {
        case .high: StatusColor.failure
        case .medium: StatusColor.warning
        case .low: StatusColor.neutral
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
        Text(title)
            .font(.caption2.weight(.semibold))
            .foregroundStyle(color)
            .frame(width: 44)
            .padding(.vertical, 2)
            .background(color.opacity(0.14), in: Capsule())
            .accessibilityLabel("Severidade \(title.lowercased())")
    }
}
