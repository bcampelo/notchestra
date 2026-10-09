import NotchestraCore
import SwiftUI

/// One musician on the stage (`Palco.dc.html`): LED in the channel color, `T3 · TESTES`, agents,
/// state pill and clock; the last log lines in SF Mono; the meter, the files touched and the round
/// pips. Decisions, failures and waiting tasks swap the log for what matters to them.
struct StageTileView: View {
    let tile: StageTile
    let log: OrchestraStage.TaskLog
    let now: Date
    let catalog: AgentCatalog?
    /// The decision this task waits for, when it has one.
    let request: ApprovalRequest?
    let isFocused: Bool
    let onOpen: () -> Void
    let onRespond: (ApprovalRequest, String) -> Void

    static let height: CGFloat = 318

    @Environment(\.colorScheme) private var scheme
    /// While the reviewer works, the small tab can bring back the executor's log.
    @State private var showsExecutor = false

    private var task: ScoreTask { tile.task }

    private func channel(_ agent: String?) -> Color {
        agent.map { Color(agentId: $0, catalog: catalog) } ?? Theme.accent
    }

    private var executorColor: Color { channel(tile.executor) }
    private var reviewerColor: Color { channel(tile.reviewer) }
    private var activeColor: Color { tile.status == .reviewing ? reviewerColor : executorColor }
    private var isWaiting: Bool {
        switch tile.status {
        case .waiting, .queued: true
        default: false
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            header
            titleBlock
            content
            footer
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, minHeight: Self.height, maxHeight: Self.height, alignment: .topLeading)
        .background(Theme.panel, in: shape)
        .overlay(alignment: .top) {
            // Inner highlight of 1 pt on dark panels, a soft shadow on light ones (MASTER).
            if scheme == .dark {
                shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.05), .clear], startPoint: .top, endPoint: .center), lineWidth: 1)
            }
        }
        .overlay(shape.strokeBorder(borderColor, lineWidth: 1))
        .background(
            shape.inset(by: -4).stroke(ringColor, lineWidth: 4)
        )
        .overlay(isFocused ? shape.inset(by: -2).stroke(Theme.accent, lineWidth: 2) : nil)
        .shadow(color: scheme == .dark ? .clear : .black.opacity(0.07), radius: 2, y: 1)
        .opacity(isWaiting ? 0.6 : 1)
        .contentShape(shape)
        .onTapGesture(perform: onOpen)
        .onChange(of: tile.status) { showsExecutor = false }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(task.label), \(task.title), \(pill.text)")
        .accessibilityAction(named: "Abrir execução", onOpen)
        .help(log.startedAt == nil && tile.round == 0 ? task.title : "Abrir a execução de \(task.id.uppercased()) (Enter)")
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: 14, style: .continuous) }

    private var borderColor: Color {
        switch tile.status {
        case .decision: Theme.accent.opacity(0.5)
        case .failed: Theme.danger.opacity(0.55)
        case .merged: Theme.success.opacity(0.6)
        case .running, .resolvingConflict, .reviewing: activeColor.opacity(0.4)
        case .queued, .waiting: Theme.hairline
        }
    }

    private var ringColor: Color {
        switch tile.status {
        case .decision: Theme.accent.opacity(0.08)
        case .failed: Theme.danger.opacity(0.07)
        case .merged: Theme.success.opacity(0.08)
        default: .clear
        }
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: 8) {
            if tile.status == .reviewing {
                HStack(spacing: -3) {
                    LED(color: executorColor, isOn: false)
                    LED(color: reviewerColor)
                }
                .help("Executor parado, revisor trabalhando")
            } else {
                LED(color: executorColor, isOn: tile.status.isActive || tile.status == .decision || tile.status == .merged)
            }
            SilkLabel(task.label, color: isWaiting ? nil : executorColor)
                .help(task.role == nil ? task.kind.title : "\(task.label) · \(task.kind.title)")
            Spacer(minLength: 4)
            StatePill(text: pill.text, color: pill.color, background: pill.background, dot: false)
            if tile.status.isActive {
                Text(clockText)
                    .font(Theme.mono)
                    .monospacedDigit()
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
                    .fixedSize()
            }
        }
    }

    /// "R2/3 · 03:12": round and time of the current run.
    private var clockText: String {
        var parts: [String] = []
        if tile.round > 0 { parts.append(tile.maxRounds > 0 ? "R\(tile.round)/\(tile.maxRounds)" : "R\(tile.round)") }
        if let started = log.startedAt { parts.append(StageClock.text(now.timeIntervalSince(started))) }
        return parts.joined(separator: " · ")
    }

    private var pill: (text: String, color: Color, background: Color?) {
        switch tile.status {
        case .running: ("Executando", Theme.accentText, nil)
        case .resolvingConflict: ("Conflito", Theme.accentText, nil)
        case .reviewing: ("Revisando", reviewerColor, nil)
        case .decision: ("Precisa de você", Theme.accentText, Theme.accent.opacity(0.14))
        case .failed: ("Falhou", Theme.dangerText, nil)
        case .merged: ("Mesclada", Theme.successText, nil)
        case .queued: ("Na fila", Theme.textTertiary, Theme.control)
        case .waiting(let deps): ("Espera " + deps.map { $0.uppercased() }.joined(separator: " · "), Theme.textTertiary, Theme.control)
        }
    }

    // MARK: Title

    private var titleBlock: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(task.title.isEmpty ? "Sem título" : task.title)
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(isWaiting ? Theme.textSecondary : Theme.textPrimary)
                .lineLimit(1)
                .help(task.title)
            agents
        }
    }

    /// "kiro-sonnet → claude-haiku", each in its channel color (grey while waiting).
    private var agents: some View {
        var text = Text(tile.executor ?? "sem executor").foregroundStyle(isWaiting ? Theme.textLabel : executorColor)
        if let reviewer = tile.reviewer {
            text = text + Text(" → ").foregroundStyle(Theme.textTertiary)
                + Text(reviewer).foregroundStyle(isWaiting ? Theme.textLabel : reviewerColor)
        }
        if tile.status == .decision, tile.round > 0 {
            text = text + Text(" · R\(tile.round)/\(tile.maxRounds)").foregroundStyle(Theme.textTertiary)
        }
        if tile.attempt > 1 {
            text = text + Text(" · tentativa \(tile.attempt)").foregroundStyle(Theme.textTertiary)
        }
        return text.font(Theme.mono).lineLimit(1)
    }

    // MARK: Content

    @ViewBuilder
    private var content: some View {
        switch tile.status {
        case .decision: decisionBox
        case .failed: failedBox
        case .queued, .waiting: waitingBox
        case .running, .resolvingConflict, .reviewing, .merged: logBox
        }
    }

    static let lineHeight: CGFloat = 18.6

    private var logHeight: CGFloat { Self.lineHeight * (tile.status == .reviewing ? 9 : 10) }

    private var shownRole: AgentRole {
        tile.status == .reviewing && !showsExecutor ? .reviewer : .executor
    }

    private var logBox: some View {
        let lines = log.lines(of: shownRole).elements
        return VStack(alignment: .leading, spacing: 4) {
            if tile.status == .reviewing {
                HStack(spacing: 4) {
                    tab("Revisor", selected: !showsExecutor) { showsExecutor = false }
                    tab("Executor", selected: showsExecutor) { showsExecutor = true }
                }
            }
            VStack(alignment: .leading, spacing: 0) {
                if lines.isEmpty {
                    Text(tile.status.isActive ? "Esperando a primeira linha do agente" : "Sem log ao vivo")
                        .foregroundStyle(Theme.logDim)
                }
                ForEach(Array(lines.enumerated()), id: \.offset) { index, line in
                    HStack(spacing: 4) {
                        StageLogLine(line: line, channel: shownRole == .reviewer ? reviewerColor : executorColor)
                        if index == lines.count - 1, tile.status.isActive {
                            Rectangle()
                                .fill(shownRole == .reviewer ? reviewerColor : executorColor)
                                .frame(width: 6, height: 12)
                                .accessibilityHidden(true)
                        }
                    }
                    .frame(height: Self.lineHeight, alignment: .leading)
                }
            }
            .font(Theme.logFont)
            .fixedSize(horizontal: false, vertical: true)
            // The last 10 lines (9 under the Revisor | Executor tab), newest at the bottom.
            .frame(maxWidth: .infinity, minHeight: logHeight, maxHeight: logHeight, alignment: .bottomLeading)
            .clipped()
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 9)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background(Theme.terminal(for: scheme), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.white.opacity(0.06)))
        .environment(\.colorScheme, .dark)
        .opacity(tile.status == .merged ? 0.7 : 1)
    }

    private func tab(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title.uppercased())
                .font(.system(size: 9.5, weight: .semibold))
                .tracking(9.5 * 0.14)
                .foregroundStyle(selected ? Theme.textPrimary : Theme.textLabel)
                .padding(.horizontal, 7)
                .padding(.vertical, 2)
                .background(selected ? Theme.panel : .clear, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .help(title == "Revisor" ? "Log do revisor" : "Voltar para o log do executor")
    }

    private var decisionBox: some View {
        VStack(alignment: .leading, spacing: 9) {
            VStack(alignment: .leading, spacing: 7) {
                Text(decisionText)
                    .font(.system(size: 12.5))
                    .foregroundStyle(Theme.textPrimary)
                    .lineSpacing(2)
                    .lineLimit(5)
                    .fixedSize(horizontal: false, vertical: true)
                if let issue = tile.issue {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(issue.severity.title)
                            .font(.system(size: 9.5, weight: .bold))
                            .tracking(0.95)
                            .foregroundStyle(issue.severity == .high ? Theme.dangerText : Theme.accentText)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 3)
                            .background((issue.severity == .high ? Theme.danger : Theme.accent).opacity(0.12),
                                        in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                        Text(issue.file ?? issue.description)
                            .font(Theme.mono)
                            .foregroundStyle(Theme.textSecondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(Theme.control.opacity(scheme == .dark ? 0.6 : 0.5), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            HStack(spacing: 6) {
                if let request, request.option(id: OrchestraApprovals.TaskOption.retry) != nil {
                    Button {
                        onRespond(request, OrchestraApprovals.TaskOption.retry)
                    } label: {
                        Text("Outro agente").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(StageButtonStyle(prominent: true))
                    .help("Tentar de novo com outro executor")
                }
                if let request, request.option(id: OrchestraApprovals.TaskOption.skip) != nil {
                    Button("Pular") { onRespond(request, OrchestraApprovals.TaskOption.skip) }
                        .buttonStyle(StageButtonStyle())
                        .help("Deixar a tarefa (e as que dependem dela) de fora e seguir")
                }
                Button("Ver", action: onOpen)
                    .buttonStyle(StageButtonStyle())
                    .help("Abrir a execução da tarefa")
            }
        }
    }

    /// "Três rodadas sem aprovação. <last summary>".
    private var decisionText: String {
        let rounds = tile.round > 0 ? "\(tile.round) \(tile.round == 1 ? "rodada" : "rodadas") sem aprovação." : "A tarefa falhou."
        if let summary = tile.verdictSummary, !summary.isEmpty { return "\(rounds) \(summary)" }
        return tile.detail.map { "\(rounds) \($0)" } ?? rounds
    }

    private var failedBox: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text(tile.detail ?? tile.verdictSummary ?? "O agente parou com erro.")
                .font(.system(size: 12.5))
                .foregroundStyle(Theme.textPrimary)
                .lineLimit(6)
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .background(Theme.danger.opacity(0.07), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            HStack {
                Spacer()
                Button("Ver", action: onOpen).buttonStyle(StageButtonStyle())
            }
        }
    }

    private var waitingBox: some View {
        VStack(alignment: .leading, spacing: 9) {
            VStack(alignment: .leading, spacing: 6) {
                if let about = about {
                    Text(about)
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.textSecondary)
                        .lineSpacing(2)
                        .lineLimit(4)
                }
                if let why = task.why {
                    Text("Por que este agente. \(why)")
                        .font(.system(size: 11.5))
                        .foregroundStyle(Theme.textLabel)
                        .lineSpacing(2)
                        .lineLimit(4)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Theme.hairline.opacity(1.4), style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
            Text(startsWhen)
                .font(.system(size: 11))
                .foregroundStyle(Theme.textTertiary)
        }
    }

    /// Description of the task, or its likely files.
    private var about: String? {
        let text = task.description.trimmingCharacters(in: .whitespacesAndNewlines)
        if !text.isEmpty { return text }
        return task.files.isEmpty ? nil : task.files.joined(separator: ", ")
    }

    private var startsWhen: String {
        guard case .waiting(let deps) = tile.status else { return "Começa quando houver vaga" }
        let ids = deps.map { $0.uppercased() }
        return ids.count == 1 ? "Começa quando a \(ids[0]) for mesclada" : "Começa quando \(MaestroSummary.list(ids)) forem mescladas"
    }

    // MARK: Footer

    @ViewBuilder
    private var footer: some View {
        if !isWaiting && tile.status != .decision {
            let rate = log.rate.rate(at: now)
            HStack(spacing: 10) {
                ChannelMeter(reading: MeterReading(rate: tile.status.isActive ? rate : 0), color: activeColor)
                Text("\(tile.status.isActive ? log.rate.displayRate(at: now) : 0) linhas/s")
                    .font(Theme.mono)
                    .foregroundStyle(Theme.textTertiary)
                    .fixedSize()
                Spacer(minLength: 4)
                files
                RoundPips(pips: tile.pips)
            }
            .accessibilityElement(children: .combine)
        }
    }

    @ViewBuilder
    private var files: some View {
        let count = log.fileCount
        if let changes = log.changes {
            (Text("+\(changes.additions)").foregroundStyle(Theme.successText)
                + Text(" −\(changes.deletions)").foregroundStyle(Theme.dangerText)
                + Text(" · \(count) arq.").foregroundStyle(Theme.textTertiary))
                .font(Theme.mono)
                .lineLimit(1)
        } else if count > 0 {
            Text("\(count) arq.")
                .font(Theme.mono)
                .foregroundStyle(Theme.textTertiary)
                .help(log.touchedFiles.joined(separator: "\n"))
        }
    }
}

/// One log line as the canvas draws it: `›` before the agent's text, the tool symbol in the channel
/// color, `$` in grey with the command, errors in red.
struct StageLogLine: View {
    let line: AgentDisplayLine
    let channel: Color

    var body: some View {
        text.lineLimit(1).truncationMode(.tail)
    }

    private var text: Text {
        if line.stream == .stderr {
            return Text(line.text).foregroundStyle(Theme.logError)
        }
        let (symbol, rest) = split
        switch line.kind {
        case .text:
            return Text("› ").foregroundStyle(Theme.logDim) + Text(line.text).foregroundStyle(Theme.logText)
        case .tool:
            return Text(symbol).foregroundStyle(channel) + Text(rest).foregroundStyle(Theme.logText)
        case .command:
            return Text(symbol).foregroundStyle(Theme.logDim) + Text(rest).foregroundStyle(Theme.logCommand)
        case .error:
            return Text(symbol).foregroundStyle(Theme.logError) + Text(rest).foregroundStyle(Theme.logText)
        }
    }

    /// "✎ " and "Edit path".
    private var split: (String, String) {
        let text = line.text
        guard let first = text.first, !first.isLetter, !first.isNumber, text.dropFirst().first == " " else { return ("", text) }
        return (String(text.prefix(2)), String(text.dropFirst(2)))
    }
}

/// Small buttons of the tiles: the amber one for the main choice, panel ones for the rest.
struct StageButtonStyle: ButtonStyle {
    var prominent = false

    @Environment(\.colorScheme) private var scheme

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: prominent ? .semibold : .regular))
            .foregroundStyle(prominent ? Theme.onAccent : Theme.textPrimary)
            .padding(.horizontal, 11)
            .padding(.vertical, 7)
            .background(prominent ? Theme.accent : Theme.panel, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .overlay(prominent ? nil : RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Theme.hairline.opacity(1.5)))
            .opacity(configuration.isPressed ? 0.75 : 1)
            .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
    }
}

extension Verdict.Severity {
    var title: String {
        switch self {
        case .high: "ALTA"
        case .medium: "MÉDIA"
        case .low: "BAIXA"
        }
    }
}
