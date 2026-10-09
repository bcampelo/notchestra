import NotchestraCore
import SwiftUI

/// Colors only with meaning, from the MASTER tokens: green approved, red rejected or failed, the
/// amber accent for what is running or asks for attention. Text variants, darker on the light theme.
enum StatusColor {
    static let running = Theme.accentText
    static let success = Theme.successText
    static let failure = Theme.dangerText
    static let warning = Theme.accentText
    static let neutral = Theme.textTertiary
}

extension RunHistory.Status {
    var symbol: String {
        switch self {
        case .running: "circle.dotted.circle.fill"
        case .interrupted: "pause.circle.fill"
        case .failed: "exclamationmark.circle.fill"
        case .finished(let outcome): outcome.symbol
        }
    }

    var color: Color {
        switch self {
        case .running: StatusColor.running
        case .interrupted: StatusColor.warning
        case .failed: StatusColor.failure
        case .finished(let outcome): outcome.color
        }
    }

    /// Fill color of the LED and the pill background (not a text color).
    var pillColor: Color {
        switch self {
        case .running: Theme.accent
        case .interrupted: Theme.accent
        case .failed: Theme.danger
        case .finished(.approved): Theme.success
        case .finished(.cancelled): Theme.idle
        case .finished: Theme.danger
        }
    }

    var title: String {
        switch self {
        case .running: "Em andamento"
        case .interrupted: "Interrompida"
        case .failed: "Erro"
        case .finished(let outcome): outcome.title
        }
    }
}

extension RunOutcome {
    var symbol: String {
        switch self {
        case .approved: "checkmark.circle.fill"
        case .maxRoundsReached: "xmark.circle.fill"
        case .executorFailed, .reviewerFailed, .invalidVerdict: "exclamationmark.circle.fill"
        case .cancelled: "stop.circle.fill"
        }
    }

    var color: Color {
        switch self {
        case .approved: StatusColor.success
        case .cancelled: StatusColor.neutral
        default: StatusColor.failure
        }
    }

    var title: String {
        switch self {
        case .approved: "Aprovada"
        case .maxRoundsReached: "Reprovada"
        case .executorFailed: "Executor falhou"
        case .reviewerFailed: "Revisor falhou"
        case .invalidVerdict: "Veredito inválido"
        case .cancelled: "Cancelada"
        }
    }
}

/// Status icon used in lists and headers.
struct StatusIcon: View {
    let status: RunHistory.Status

    var body: some View {
        Image(systemName: status.symbol)
            .symbolRenderingMode(.hierarchical)
            .foregroundStyle(status.color)
            .accessibilityLabel(status.title)
    }
}

extension RunRecord {
    /// First non-empty line of the task, for lists and titles.
    var taskSummary: String {
        config.task.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .first { !$0.isEmpty } ?? "Sem tarefa"
    }
}

extension Formatters {
    /// The interface is written in Portuguese; dates follow it regardless of the bundle localization.
    static let locale = Locale(identifier: "pt_BR")

    /// "há 5 min", "ontem".
    static func relative(_ date: Date, now: Date = Date()) -> String {
        let formatter = RelativeDateTimeFormatter()
        formatter.locale = locale
        formatter.unitsStyle = .short
        formatter.dateTimeStyle = .named
        if abs(now.timeIntervalSince(date)) < 60 { return "agora" }
        return formatter.localizedString(for: date, relativeTo: now)
    }

    /// "7 de out. de 2026, 18:00".
    static func dateTime(_ date: Date) -> String {
        date.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened).locale(locale))
    }
}
