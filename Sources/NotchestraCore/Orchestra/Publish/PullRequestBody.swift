import Foundation

/// Title and Markdown body of the pull request of an orchestra: the request, the plan, who did and
/// reviewed each task with which model, the verdicts, the tests and the cost. In Portuguese, like
/// the app.
public enum PullRequestBody {
    public static let maxTitleLength = 70

    /// First line of the request, cut at 70 characters.
    public static func title(request: String) -> String {
        let line = request.split(whereSeparator: \.isNewline).first.map(String.init)?
            .trimmingCharacters(in: .whitespaces) ?? ""
        guard !line.isEmpty else { return "Notchestra" }
        guard line.count > maxTitleLength else { return line }
        return String(line.prefix(maxTitleLength - 1)).trimmingCharacters(in: .whitespaces) + "…"
    }

    public static func make(state: OrchestraState, summary: OrchestraSummary, catalog: AgentCatalog?) -> String {
        var lines: [String] = ["## Pedido", "", state.request.trimmingCharacters(in: .whitespacesAndNewlines), ""]
        if let plan = state.score?.summary, !plan.isEmpty {
            lines += ["## Plano", "", plan, ""]
        }

        lines += ["## Tarefas", "", "| Tarefa | Feita por | Revisada por | Rodadas | Veredito |", "|---|---|---|---|---|"]
        for task in state.orderedTasks {
            let progress = state.progress(of: task.id)
            let name = "\(task.id.uppercased()) · \(task.title)" + (progress.wave > 0 ? " (onda \(progress.wave))" : "")
            let executor = (progress.executor ?? task.executor).map { AgentLabel.text(agentId: $0, catalog: catalog) } ?? "—"
            let reviewer = (progress.reviewer ?? task.reviewer).map { AgentLabel.text(agentId: $0, catalog: catalog) } ?? "—"
            let rounds = progress.round > 0 ? "\(progress.round)" : "—"
            lines.append("| \(cell(name)) | \(cell(executor)) | \(cell(reviewer)) | \(rounds) | \(cell(verdict(of: progress))) |")
        }
        lines.append("")

        lines += ["## Revisão final", ""]
        if state.finalVerdicts.isEmpty {
            lines.append(state.finalReviewDetail.map { "Não rodou: \($0)" } ?? "Sem revisão final nesta orquestra.")
        }
        for wave in state.finalVerdicts.keys.sorted() {
            guard let verdict = state.finalVerdicts[wave] else { continue }
            let when = wave == 0 ? "" : " (depois da onda \(wave))"
            lines.append("\(verdict.approved ? "✅ Aprovada" : "❌ Reprovada")\(when): \(verdict.summary)")
            for issue in verdict.issues {
                lines.append("- [\(issue.severity.rawValue)] \(issue.description)" + (issue.file.map { " (`\($0)`)" } ?? ""))
            }
        }
        lines.append("")

        lines += ["## Testes", "", tests(summary.tests), ""]

        lines += ["## Custo", ""]
        lines.append("- Estimado: \(CostFormat.estimate(summary.estimatedUSD, .portuguese))")
        lines.append("- Real: \(CostFormat.real(summary.real, .portuguese))")
        if let priciest = summary.priciest, priciest.isMeaningful {
            let percent = Int((priciest.saving * 100).rounded())
            lines.append("- Só com \(priciest.label): ≈ \(CostFormat.usd(priciest.priciestUSD, .portuguese)) (esta orquestra custou \(percent)% menos)")
        }
        lines.append("- Tempo: \(duration(summary.durationSeconds)) · \(summary.merged) de \(summary.total) tarefas mescladas"
                     + (summary.caughtTotal > 0 ? " · \(summary.caughtTotal) \(summary.caughtTotal == 1 ? "problema pego" : "problemas pegos") pelos revisores" : ""))
        lines += ["", "---", "Feito com o Notchestra" + (state.orchestraId.map { " · orquestra `\($0)`" } ?? "")
                  + (state.integrationBranch.map { " · branch `\($0)`" } ?? "")]
        return lines.joined(separator: "\n") + "\n"
    }

    static func verdict(of progress: OrchestraState.TaskProgress) -> String {
        switch progress.status {
        case .skipped: return "⏭ Pulada" + (progress.skippedBecause.map { " (depende de \($0.uppercased()))" } ?? "")
        case .cancelled: return "■ Cancelada"
        case .merged:
            return "✅ " + (progress.lastVerdict?.summary ?? "Mesclada")
        default:
            return progress.lastVerdict.map { ($0.approved ? "✅ " : "❌ ") + $0.summary } ?? "—"
        }
    }

    static func tests(_ result: TestGateResult?) -> String {
        guard let result else { return "Não rodaram." }
        let command = result.command.map { "`\($0.display)`" } ?? "Os testes"
        let time = duration(result.durationSeconds)
        switch result.status {
        case .passed: return "✅ \(command) passou em \(time)." + (result.lastLine.map { " \($0)" } ?? "")
        case .failed:
            return "❌ \(command) falhou (código \(result.exitCode ?? 1)) em \(time)." + (result.lastLine.map { " \($0)" } ?? "")
        case .couldNotRun: return "⚠️ \(command) não rodou: \(result.detail ?? "erro desconhecido")."
        case .noTests: return "Sem testes detectados no projeto."
        case .skipped: return "Testes desligados nesta orquestra."
        }
    }

    /// \"42 s\", \"12 min\", \"1 h 05 min\".
    public static func duration(_ seconds: Double) -> String {
        let total = Int(seconds.rounded())
        if total < 60 { return "\(total) s" }
        let minutes = total / 60
        if minutes < 60 { return "\(minutes) min" }
        return "\(minutes / 60) h \(String(format: "%02d", minutes % 60)) min"
    }

    private static func cell(_ text: String) -> String {
        text.replacingOccurrences(of: "|", with: "\\|").replacingOccurrences(of: "\n", with: " ")
    }
}
