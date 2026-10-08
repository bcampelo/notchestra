import AppKit
import NotchestraCore
import SwiftUI

/// Top of the run detail: task, project folder, status pill, round, elapsed time and actions.
struct RunHeaderView: View {
    let detail: RunDetail
    let record: RunRecord?
    let status: RunHistory.Status
    let canCancel: Bool
    let onCancel: () -> Void

    private var folder: URL? {
        record.map { URL(fileURLWithPath: $0.config.workingDirectory, isDirectory: true) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 16) {
                Text(record?.taskSummary ?? "Execução")
                    .font(.title2.weight(.semibold))
                    .lineLimit(2)
                    .textSelection(.enabled)
                    .help(record?.config.task ?? "")
                Spacer(minLength: 12)
                actions
            }

            if let folder {
                HStack(spacing: 6) {
                    Button {
                        NSWorkspace.shared.activateFileViewerSelecting([folder])
                    } label: {
                        Label((folder.path as NSString).abbreviatingWithTildeInPath, systemImage: "folder")
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    .buttonStyle(.link)
                    .help("Mostrar no Finder")
                    if let branch = record?.branch {
                        Text("·").foregroundStyle(.tertiary)
                        Label(branch, systemImage: "arrow.triangle.branch")
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .textSelection(.enabled)
                    }
                }
                .font(.callout)
            }

            HStack(spacing: 14) {
                StatusPill(status: status, isCancelling: detail.state.isCancelling)
                if detail.state.round > 0 {
                    Label("Rodada \(detail.state.round) de \(detail.maxRounds)", systemImage: "arrow.triangle.2.circlepath")
                        .monospacedDigit()
                }
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    Label(Formatters.elapsed(elapsed(at: context.date)), systemImage: "clock")
                        .monospacedDigit()
                }
            }
            .font(.callout)
            .foregroundStyle(.secondary)
            .labelStyle(.titleAndIcon)
        }
    }

    @ViewBuilder
    private var actions: some View {
        HStack(spacing: 8) {
            if canCancel || detail.state.isCancelling {
                Button(role: .cancel, action: onCancel) {
                    Label(detail.state.isCancelling ? "Cancelando…" : "Cancelar", systemImage: "stop.fill")
                }
                .disabled(!canCancel)
                .help("Cancelar a execução")
            }
            Button {
                if let folder { NSWorkspace.shared.open(folder) }
            } label: {
                Label("Abrir pasta", systemImage: "folder")
            }
            .help("Abrir a pasta do projeto no Finder")
            Button {
                if let folder { Self.openInTerminal(folder) }
            } label: {
                Label("Abrir no terminal", systemImage: "terminal")
            }
            .help("Abrir a pasta do projeto no Terminal")
        }
        .controlSize(.regular)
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

/// Capsule with the run status, tinted with the status color.
struct StatusPill: View {
    let status: RunHistory.Status
    var isCancelling = false

    var body: some View {
        Label(isCancelling ? "Cancelando" : status.title, systemImage: status.symbol)
            .font(.callout.weight(.medium))
            .foregroundStyle(status.color)
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(status.color.opacity(0.14), in: Capsule())
            .accessibilityLabel("Status: \(isCancelling ? "Cancelando" : status.title)")
    }
}
