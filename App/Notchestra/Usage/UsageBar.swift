import NotchestraCore
import SwiftUI

/// Limit bar (docs/design/MASTER.md): 3–4 pt track, fill in the channel color, value in SF Mono on
/// the right, reset time below. Stale data is grey with "atualizado há X".
struct UsageBar: View {
    let window: UsageWindow
    let channel: Color
    let isStale: Bool
    let readAt: Date
    let now: Date
    /// Name shown before the reset line ("5h", "7 dias"). Nil hides it.
    var label: String?
    var height: CGFloat = 4

    private var percent: Double { window.currentPercent(now: now) }
    private var isHigh: Bool { percent >= UsageSnapshot.warningPercent }

    /// Theme tokens are explicit sRGB: the system orange and secondary lose their fill in the
    /// sidebar's vibrancy.
    static let high = Theme.accent
    static let stale = Theme.idle

    private var fill: Color {
        if isStale { return Self.stale }
        return isHigh ? Self.high : channel
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 8) {
                GeometryReader { proxy in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.primary.opacity(0.1))
                        Capsule().fill(fill)
                            .frame(width: max(percent > 0 ? height : 0, proxy.size.width * percent / 100))
                    }
                }
                .frame(height: height)
                Text(UsageText.percent(percent))
                    .font(.system(.caption, design: .monospaced).weight(.medium))
                    .foregroundStyle(isStale ? AnyShapeStyle(.secondary) : isHigh ? AnyShapeStyle(Self.high) : AnyShapeStyle(.primary))
                    .frame(minWidth: 34, alignment: .trailing)
            }
            Text(caption)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(UsageText.spoken(window, now: now) + (isStale ? ", atualizado \(UsageText.age(readAt, now: now))" : ""))
    }

    private var caption: String {
        if isStale { return "atualizado \(UsageText.age(readAt, now: now))" }
        let reset = UsageText.reset(window.resetsAt, now: now)
        return [label, reset].compactMap { $0 }.joined(separator: " · ")
    }
}

/// One agent in the limits lists: name and the most used window, or why there is no data.
/// `allWindows` lists every window (island); otherwise only the most used one (sidebar).
struct UsageAgentRow: View {
    let agent: AgentDefinition
    let entry: UsageBoard.Entry?
    let isReading: Bool
    let now: Date
    var allWindows = false
    var onEnable: (() -> Void)?

    var body: some View {
        if allWindows {
            island
        } else {
            sidebar
        }
    }

    /// Sidebar (`Janela.dc.html`): "Claude · 5h" and the percent on one line, the 3 pt limit bar of the
    /// MASTER and the reset time in SF Mono. Above 80% the bar and the value turn amber; stale data is grey.
    @ViewBuilder
    private var sidebar: some View {
        if let snapshot = entry?.snapshot, let window = snapshot.mostUsed(now: now) {
            let percent = window.currentPercent(now: now)
            let stale = snapshot.isStale(now: now)
            let high = percent >= UsageSnapshot.warningPercent
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    Text("\(agent.name) · \(UsageText.shortName(window))")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    Text(UsageText.percent(percent))
                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                        .foregroundStyle(stale ? Theme.textLabel : high ? Theme.accentText : Theme.textPrimary)
                }
                LimitBar(
                    fraction: percent / 100, color: stale ? UsageBar.stale : high ? UsageBar.high : Theme.channel(of: agent),
                    value: "", height: 3
                )
                if let caption = caption(window: window, snapshot: snapshot, stale: stale) {
                    Text(caption)
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(Theme.textLabel)
                        .lineLimit(1)
                }
            }
            .help(help)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(agent.name): " + UsageText.spoken(window, now: now) + (stale ? ", atualizado \(UsageText.age(snapshot.readAt, now: now))" : ""))
        } else {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(agent.name)
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    if isReading { ProgressView().controlSize(.mini) }
                }
                content
            }
            .help(help)
        }
    }

    private func caption(window: UsageWindow, snapshot: UsageSnapshot, stale: Bool) -> String? {
        if stale { return "atualizado \(UsageText.age(snapshot.readAt, now: now))" }
        return UsageText.reset(window.resetsAt, now: now)
    }

    private var island: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Circle().fill(Theme.channel(of: agent)).frame(width: 7, height: 7)
                    .accessibilityHidden(true)
                Text(agent.name)
                    .font(.callout.weight(.medium))
                    .lineLimit(1)
                Spacer(minLength: 4)
                if isReading && entry?.snapshot == nil {
                    ProgressView().controlSize(.mini)
                }
            }
            content
        }
        .help(help)
    }

    @ViewBuilder
    private var content: some View {
        if let snapshot = entry?.snapshot, !snapshot.windows.isEmpty {
            let windows = allWindows ? ordered(snapshot) : [snapshot.mostUsed(now: now)].compactMap { $0 }
            ForEach(windows) { window in
                UsageBar(
                    window: window, channel: Theme.channel(of: agent), isStale: snapshot.isStale(now: now),
                    readAt: snapshot.readAt, now: now,
                    label: allWindows || snapshot.windows.count > 1 ? UsageText.shortName(window) : nil
                )
            }
        } else if let problem = entry?.problem {
            HStack(spacing: 6) {
                Text(UsageText.problem(problem, kind: UsageSources.kind(for: agent)))
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.textTertiary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                if problem == .statusLineNotEnabled, let onEnable {
                    Button("Ativar…", action: onEnable)
                        .buttonStyle(.plain)
                        .foregroundStyle(Theme.accentText)
                        .font(.caption)
                }
            }
        } else {
            Text("Lendo…")
                .font(.system(size: 11))
                .foregroundStyle(Theme.textTertiary)
        }
    }

    /// Shortest window first (5h before 7 dias).
    private func ordered(_ snapshot: UsageSnapshot) -> [UsageWindow] {
        let order: [UsageWindow.Span] = [.fiveHours, .day, .week, .month, .unknown]
        return snapshot.windows.enumerated().sorted {
            let a = order.firstIndex(of: $0.element.span) ?? 9, b = order.firstIndex(of: $1.element.span) ?? 9
            return a != b ? a < b : $0.offset < $1.offset
        }.map(\.element)
    }

    private var help: String {
        var lines: [String] = []
        if let snapshot = entry?.snapshot {
            lines += ordered(snapshot).map { "\(UsageText.shortName($0)): \(UsageText.spoken($0, now: now))" }
            if let plan = snapshot.plan { lines.append("Plano: \(plan)") }
            lines.append("Atualizado \(UsageText.age(snapshot.readAt, now: now))")
        }
        if let problem = entry?.problem {
            if entry?.snapshot != nil { lines.append("Última leitura falhou.") }
            if let detail = UsageText.problemDetail(problem) { lines.append(detail) }
        }
        return lines.joined(separator: "\n")
    }
}
