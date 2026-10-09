import AppKit
import NotchestraCore
import SwiftUI

/// Top of the run detail (`Janela.dc.html`): project and branch, the task as the title, the state pill
/// with round, clock and criteria, and the actions. For an orchestra task the folder is the project
/// and the branch the task's (its worktree is removed when the orchestra ends).
struct RunHeaderView: View {
    let detail: RunDetail
    let record: RunRecord?
    let status: RunHistory.Status
    let canCancel: Bool
    let onCancel: () -> Void

    private var location: RunLocation? { record.map(RunLocation.init) }

    private var folder: URL? {
        location.map { URL(fileURLWithPath: $0.folder, isDirectory: true) }
    }

    var body: some View {
        HStack(alignment: .top, spacing: 24) {
            VStack(alignment: .leading, spacing: 10) {
                if let location { locationLine(location) }
                Text(record?.taskSummary ?? "Execução")
                    .font(.system(size: 24, weight: .bold))
                    .tracking(-0.02 * 24)
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
                    .help(record?.config.task ?? "")
                    .accessibilityAddTraits(.isHeader)
                stateLine
            }
            Spacer(minLength: 12)
            actions
        }
    }

    private func locationLine(_ location: RunLocation) -> some View {
        HStack(spacing: 8) {
            Button {
                if let folder { NSWorkspace.shared.activateFileViewerSelecting([folder]) }
            } label: {
                SilkLabel(location.taskLabel.map { "\(location.projectName) · \($0)" } ?? location.projectName)
            }
            .buttonStyle(.plain)
            .help("\((location.folder as NSString).abbreviatingWithTildeInPath) · mostrar no Finder")
            if let line = location.branchLine {
                Text(line)
                    .font(Theme.mono)
                    .foregroundStyle(Theme.textLabel)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .textSelection(.enabled)
                    .help(location.branch ?? "")
            }
        }
    }

    private var stateLine: some View {
        HStack(spacing: 12) {
            pill
            if detail.state.round > 0 {
                Text("R\(detail.state.round)/\(detail.maxRounds)")
                    .font(.system(size: 13, design: .monospaced))
                    .foregroundStyle(Theme.textPrimary)
                    .accessibilityLabel("Rodada \(detail.state.round) de \(detail.maxRounds)")
                dot
            }
            TimelineView(.periodic(from: .now, by: 1)) { context in
                let seconds = elapsed(at: context.date)
                Text(StageClock.text(seconds))
                    .font(.system(size: 13, design: .monospaced))
                    .foregroundStyle(Theme.textPrimary)
                    .accessibilityLabel("Tempo: \(Formatters.elapsed(seconds))")
            }
            if let criteria = record?.config.acceptanceCriteria.count, criteria > 0 {
                dot
                Text(criteria == 1 ? "1 critério" : "\(criteria) critérios")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.textTertiary)
                    .help(record?.config.acceptanceCriteria.map { "• \($0)" }.joined(separator: "\n") ?? "")
            }
        }
    }

    private var dot: some View {
        Text("·").foregroundStyle(Theme.ledOff).accessibilityHidden(true)
    }

    /// REVISANDO while the reviewer plays, RODANDO while the executor does, the outcome at the end.
    private var pill: some View {
        let isLive = status == .running
        let title: String
        if detail.state.isCancelling {
            title = "Cancelando"
        } else if isLive, detail.state.activeAgent?.role == .reviewer {
            title = "Revisando"
        } else if isLive {
            title = "Rodando"
        } else {
            title = status.title
        }
        return StatePill(text: title, color: status.color, background: status.pillColor.opacity(status == .running ? 0.14 : 0.12), glows: isLive)
            .accessibilityLabel("Status: \(title)")
    }

    @ViewBuilder
    private var actions: some View {
        HStack(spacing: 8) {
            Button {
                if let folder { NSWorkspace.shared.open(folder) }
            } label: {
                Text("Abrir pasta")
            }
            .buttonStyle(.themeSecondary)
            .help(record?.orchestra == nil ? "Abrir a pasta do projeto no Finder" : "Abrir a pasta do projeto da orquestra no Finder")
            Button {
                if let folder { Self.openInTerminal(folder) }
            } label: {
                Text("Terminal")
            }
            .buttonStyle(.themeSecondary)
            .help("Abrir a pasta do projeto no Terminal")
            if canCancel || detail.state.isCancelling {
                Button(role: .cancel, action: onCancel) {
                    Text(detail.state.isCancelling ? "Cancelando…" : "Cancelar")
                }
                .buttonStyle(.themeDanger)
                .disabled(!canCancel)
                .help("Cancelar a execução")
            }
        }
        .disabled(folder == nil)
        .fixedSize()
    }

    private func elapsed(at now: Date) -> TimeInterval {
        if detail.state.startedAt != nil { return detail.state.elapsed(at: now) }
        guard let record else { return 0 }
        return (record.finishedAt ?? now).timeIntervalSince(record.startedAt)
    }

    static func openInTerminal(_ folder: URL) {
        guard let terminal = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Terminal") else { return }
        NSWorkspace.shared.open([folder], withApplicationAt: terminal, configuration: NSWorkspace.OpenConfiguration())
    }
}

/// Capsule with the run status (MASTER state pill).
struct StatusPill: View {
    let status: RunHistory.Status
    var isCancelling = false

    var body: some View {
        StatePill(text: isCancelling ? "Cancelando" : status.title, color: status.color, glows: status == .running)
            .accessibilityLabel("Status: \(isCancelling ? "Cancelando" : status.title)")
    }
}
