import NotchestraCore
import SwiftUI

/// The first use assistant (Ajustes > "Configurar agentes de novo" opens it again). Three screens:
/// the CLIs found with their LED, the files that will be written, and the example orchestra.
struct SetupWizardView: View {
    @Bindable var model: SetupWizardModel
    /// Off for snapshots, where the window is not a real scene.
    var managesDock = true
    /// Taller in the snapshot of the files screen, to show what the window scrolls to.
    var height: CGFloat = SetupWizardView.size.height

    static let windowID = "setup"
    static let size = CGSize(width: 760, height: 720)

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider().overlay(Theme.hairline)
            ZStack {
                switch model.step {
                case .agents: SetupAgentsStep(model: model).transition(.opacity)
                case .files: SetupFilesStep(model: model).transition(.opacity)
                case .demo: SetupDemoStep(model: model).transition(.opacity)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .themeAnimation(.troca, value: model.step)
            Divider().overlay(Theme.hairline)
            footer
        }
        .frame(width: Self.size.width, height: height)
        .background(Theme.window)
        .foregroundStyle(Theme.textPrimary)
        .buttonStyle(.themeSecondary)
        .tint(Theme.accent)
        .onAppear { if managesDock { DockPolicy.windowOpened(Self.windowID) } }
        .onDisappear { if managesDock { DockPolicy.windowClosed(Self.windowID) } }
        .sheet(item: Bindable(model.claudeLimits).pendingPlan) { plan in
            ClaudeLimitsReview(plan: plan, error: model.claudeLimits.error,
                               onConfirm: model.claudeLimits.confirm, onCancel: model.claudeLimits.cancel)
        }
    }

    // MARK: Header and footer

    private var header: some View {
        HStack(spacing: 14) {
            MascotView(pose: model.step == .demo ? .bravo : .listening, width: 40)
            VStack(alignment: .leading, spacing: 3) {
                Text("Configurar agentes")
                    .font(Theme.sectionFont)
                Text("Três passos, sem editar JSON.")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.textTertiary)
            }
            Spacer()
            SetupStepIndicator(current: model.step)
        }
        .padding(.horizontal, 24)
        .padding(.top, 22)
        .padding(.bottom, 16)
    }

    @ViewBuilder private var footer: some View {
        HStack(spacing: 10) {
            switch model.step {
            case .agents:
                Button("Cancelar", action: model.cancel)
                    .keyboardShortcut(.cancelAction)
                Spacer()
                Text(selectionSummary)
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.textTertiary)
                Button("Continuar", action: model.goToFiles)
                    .buttonStyle(.themePrimary)
                    .keyboardShortcut(.defaultAction)
                    .disabled(model.isDetecting || !model.setup.canWrite)
            case .files:
                Button("Voltar", action: model.back)
                Spacer()
                Button("Gravar arquivos", action: model.write)
                    .buttonStyle(.themePrimary)
                    .keyboardShortcut(.defaultAction)
                    .disabled(!model.setup.canWrite)
            case .demo:
                Button("Pular", action: model.finish)
                    .keyboardShortcut(.cancelAction)
                Spacer()
                Button(model.demo == .creating ? "Criando…" : "Criar e abrir no compositor", action: model.startDemo)
                    .buttonStyle(.themePrimary)
                    .keyboardShortcut(.defaultAction)
                    .disabled(model.demo == .creating)
            }
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 14)
        .background(Theme.sidebar)
    }

    private var selectionSummary: String {
        if model.isDetecting { return "Procurando…" }
        let count = model.setup.catalog.agents.count
        switch count {
        case 0: return "Marque pelo menos um agente"
        case 1: return "1 entrada no agents.json"
        default: return "\(count) entradas no agents.json"
        }
    }
}

/// `1 AGENTES · 2 ARQUIVOS · 3 PRIMEIRA ORQUESTRA`, the current one lit.
private struct SetupStepIndicator: View {
    let current: SetupWizardModel.Step

    var body: some View {
        HStack(spacing: 12) {
            ForEach(SetupWizardModel.Step.allCases) { step in
                HStack(spacing: 6) {
                    LED(color: step.rawValue < current.rawValue ? Theme.success : Theme.accent,
                        isOn: step.rawValue <= current.rawValue, size: 7)
                    SilkLabel("\(step.rawValue + 1) \(step.title)",
                              color: step == current ? Theme.accentText : nil)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Passo \(current.rawValue + 1) de 3, \(current.title)")
    }
}

// MARK: Screen 1 · Agentes

private struct SetupAgentsStep: View {
    @Bindable var model: SetupWizardModel

    var body: some View {
        FilledScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Agentes encontrados")
                            .font(.system(size: 15, weight: .semibold))
                        Text("Procuramos no PATH do seu shell. Versão e login são conferidos pelos próprios CLIs, sem gastar turno de modelo.")
                            .font(Theme.bodyFont)
                            .foregroundStyle(Theme.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 16)
                    Button {
                        model.detect()
                    } label: {
                        Label(model.isDetecting ? "Procurando…" : "Procurar de novo", systemImage: "arrow.clockwise")
                    }
                    .disabled(model.isDetecting)
                }

                VStack(spacing: 0) {
                    ForEach(Array(model.detections.enumerated()), id: \.element.id) { index, found in
                        if index > 0 { Divider().overlay(Theme.hairline) }
                        SetupCLIRow(found: found, isOn: model.selected.contains(found.id)) {
                            model.toggle(found.id)
                        }
                        .cascadeItem(index)
                    }
                    if model.detections.isEmpty {
                        HStack(spacing: 10) {
                            ProgressView().controlSize(.small)
                            Text("Procurando kiro-cli, claude, codex, agy, cursor-agent, aider, opencode e amp…")
                                .foregroundStyle(Theme.textTertiary)
                        }
                        .frame(maxWidth: .infinity, minHeight: 120)
                    }
                }
                .cascadeList(id: model.detections.map(\.id))
                .themePanel(radius: Theme.Radius.tile, padding: 0)

                Text("Agentes sem argumentos conferidos nesta máquina aparecem, mas não entram no agents.json. Os argumentos esperados estão em docs/AGENTES.md.")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(24)
        }
    }
}

/// One CLI: LED, name and executable, version, login and models, and the checkbox.
private struct SetupCLIRow: View {
    let found: CLIDetection
    let isOn: Bool
    let toggle: () -> Void

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            LED(color: ledColor, isOn: found.light != .off, size: 8)
                .frame(width: 10)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Text(found.cli.name)
                        .font(.system(size: 13, weight: .semibold))
                    Text(found.cli.executable)
                        .font(Theme.mono)
                        .foregroundStyle(Theme.textTertiary)
                    if let version = found.version {
                        Text(version)
                            .font(Theme.mono)
                            .foregroundStyle(Theme.textLabel)
                            .lineLimit(1)
                    }
                }
                Text(status)
                    .font(.system(size: 12))
                    .foregroundStyle(statusColor)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 12)
            if let models = found.models {
                Text(models.count == 1 ? "1 modelo" : "\(models.count) modelos")
                    .font(Theme.mono)
                    .foregroundStyle(Theme.textTertiary)
            }
            if found.isSelectable {
                Toggle(isOn: Binding(get: { isOn }, set: { _ in toggle() })) { EmptyView() }
                    .toggleStyle(.checkbox)
                    .labelsHidden()
                    .accessibilityLabel("Usar \(found.cli.name)")
            } else {
                Color.clear.frame(width: 16, height: 16)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 9)
        .opacity(found.isInstalled ? 1 : 0.62)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private var ledColor: Color {
        switch found.light {
        case .ready: Theme.channel(AgentChannel.of(agentId: found.cli.id, executable: found.cli.executable, family: found.cli.family))
        case .attention: Theme.accent
        case .off: Theme.ledOff
        }
    }

    private var status: String {
        switch found.login {
        case .loggedIn(let detail): "Logado" + (detail.map { " · \($0)" } ?? "")
        case .loggedOut:
            "Não está logado. Rode \(found.cli.loginCommand ?? found.cli.executable) no Terminal e procure de novo."
        case .unknown(let detail):
            "Não deu para conferir o login" + (detail.map { " (\($0))" } ?? "") + "."
        case .notChecked: "Instalado. Argumentos ainda não conferidos, fica de fora."
        case .notInstalled: "Não encontrado"
        }
    }

    private var statusColor: Color {
        switch found.login {
        case .loggedIn: Theme.textSecondary
        case .loggedOut, .unknown, .notChecked: Theme.accentText
        case .notInstalled: Theme.textTertiary
        }
    }
}

// MARK: Screen 2 · Arquivos

private struct SetupFilesStep: View {
    @Bindable var model: SetupWizardModel

    var body: some View {
        FilledScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("O que vai ser gravado")
                        .font(.system(size: 15, weight: .semibold))
                    Text("Confira antes de gravar. O que já existir vai para uma cópia de segurança.")
                        .font(Theme.bodyFont)
                        .foregroundStyle(Theme.textSecondary)
                }

                agentsPanel
                rolesPanel
                filesPanel
                if model.offersClaudeLimits { claudeLimitsPanel }

                if let error = model.writeError {
                    Label(error, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(StatusColor.warning)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(24)
        }
    }

    private var catalog: AgentCatalog { model.setup.catalog }

    private var agentsPanel: some View {
        VStack(alignment: .leading, spacing: 10) {
            SilkLabel("agents.json · \(catalog.agents.count) agentes")
            ForEach(model.detections.filter { model.setup.agentsByCLI[$0.id] != nil }) { found in
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(found.cli.name)
                        .font(.system(size: 12.5, weight: .semibold))
                        .frame(width: 168, alignment: .leading)
                    SetupFlow(spacing: 6) {
                        ForEach(model.setup.agentsByCLI[found.id] ?? [], id: \.self) { id in
                            SetupAgentChip(id: id, catalog: catalog)
                        }
                    }
                }
            }
            let notOffered = model.setup.skipped.compactMap { skip -> String? in
                if case .modelNotOffered(let id, let model) = skip { "\(id) (\(model))" } else { nil }
            }
            if !notOffered.isEmpty {
                Text("Variantes que o CLI não oferece nesta conta ficaram de fora: \(notOffered.joined(separator: ", ")).")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .themePanel()
    }

    private var rolesPanel: some View {
        let roles = model.setup.roles
        return VStack(alignment: .leading, spacing: 10) {
            SilkLabel("routing.json e models.json")
            if let maestro = roles.maestro {
                role("Maestro", [maestro], note: "planeja e faz a revisão final")
            }
            role("Fazem", roles.executors, note: nil)
            role("Revisam", roles.reviewers, note: nil)
            Text("Entre os que podem, o roteador escolhe o mais barato que dá conta da tarefa, com os preços e níveis do models.json.")
                .font(.system(size: 11.5))
                .foregroundStyle(Theme.textTertiary)
                .fixedSize(horizontal: false, vertical: true)
            ForEach(model.setup.warnings, id: \.self) { warning in
                Label(Self.text(warning), systemImage: "exclamationmark.triangle.fill")
                    .font(.system(size: 12))
                    .foregroundStyle(StatusColor.warning)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .themePanel()
    }

    private func role(_ title: String, _ ids: [String], note: String?) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(title)
                .font(.system(size: 12.5, weight: .semibold))
                .frame(width: 72, alignment: .leading)
            SetupFlow(spacing: 6) {
                ForEach(ids.prefix(4), id: \.self) { SetupAgentChip(id: $0, catalog: catalog) }
                if ids.count > 4 {
                    Text("+\(ids.count - 4)")
                        .font(Theme.mono)
                        .foregroundStyle(Theme.textTertiary)
                        .help(ids.dropFirst(4).map { AgentLabel.text(agentId: $0, catalog: catalog) }.joined(separator: ", "))
                }
                if let note {
                    Text(note).font(.system(size: 12)).foregroundStyle(Theme.textTertiary)
                }
            }
        }
    }

    private var filesPanel: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                SilkLabel("Arquivos")
                Spacer()
                Text(model.displayPath(model.files.directory))
                    .font(Theme.mono)
                    .foregroundStyle(Theme.textTertiary)
                    .lineLimit(1)
                    .truncationMode(.head)
            }
            ForEach(model.plan.entries) { entry in
                HStack(spacing: 10) {
                    Image(systemName: entry.exists ? "doc.on.doc" : "doc.badge.plus")
                        .foregroundStyle(Theme.textTertiary)
                        .frame(width: 18)
                    Text(entry.name)
                        .font(Theme.monoBody)
                        .lineLimit(1)
                        .truncationMode(.head)
                    Spacer(minLength: 8)
                    StatePill(text: Self.state(entry), color: entry.exists && entry.changes ? StatusColor.warning : StatusColor.neutral, dot: false)
                }
            }
            if let backup = model.plan.backupDirectory {
                Text("Antes de gravar, uma cópia dos arquivos que existem vai para \(model.displayPath(backup)).")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .themePanel()
    }

    private var claudeLimitsPanel: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                SilkLabel("Limites do Claude")
                Text(model.claudeLimits.isEnabled
                     ? "Ativados. O Notchestra lê os limites de 5 horas e de 7 dias pela status line do Claude Code."
                     : "Para ver os limites de 5 horas e de 7 dias do Claude Code, o Notchestra instala uma status line. Você vê as mudanças antes.")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 12)
            if model.claudeLimits.isEnabled {
                StatePill(text: "Ativado", color: StatusColor.success)
            } else {
                Button("Ativar limites do Claude…") { model.claudeLimits.review() }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .themePanel()
    }

    static func state(_ entry: SetupFiles.Entry) -> String {
        if !entry.exists { return "Novo" }
        return entry.changes ? "Substitui" : "Sem mudança"
    }

    static func text(_ warning: AgentSetup.Warning) -> String {
        switch warning {
        case .noAgents: "Nenhum agente escolhido."
        case .singleAgent: "Só um agente: uma tarefa precisa de quem faz e de outro que revisa. Instale ou marque mais um."
        case .noWriter: "Nenhum agente que edita arquivos (Kiro ou Gemini). Claude e Codex vão fazer e revisar, mas no agents.json eles só leem."
        }
    }
}

/// `● KIRO · OPUS` in the channel color.
private struct SetupAgentChip: View {
    let id: String
    let catalog: AgentCatalog

    var body: some View {
        HStack(spacing: 6) {
            LED(color: Theme.channel(agentId: id, catalog: catalog), size: 6)
            SilkLabel(AgentLabel.text(agentId: id, catalog: catalog), color: Theme.channelText(agentId: id, catalog: catalog), size: 10)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(Theme.channel(agentId: id, catalog: catalog).opacity(0.10), in: Capsule())
        .fixedSize()
    }
}

/// Wraps chips onto as many lines as needed.
private struct SetupFlow: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(width: proposal.width ?? .infinity, subviews: subviews)
        let width = rows.map { $0.width }.max() ?? 0
        let height = rows.reduce(0) { $0 + $1.height } + spacing * CGFloat(max(0, rows.count - 1))
        return CGSize(width: proposal.width ?? width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in arrange(width: bounds.width, subviews: subviews) {
            var x = bounds.minX
            for index in row.items {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(at: CGPoint(x: x, y: y + (row.height - size.height) / 2), proposal: .unspecified)
                x += size.width + spacing
            }
            y += row.height + spacing
        }
    }

    private struct Row { var items: [Int] = []; var width: CGFloat = 0; var height: CGFloat = 0 }

    private func arrange(width: CGFloat, subviews: Subviews) -> [Row] {
        var rows: [Row] = [Row()]
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            let extra = rows[rows.count - 1].items.isEmpty ? size.width : size.width + spacing
            if rows[rows.count - 1].width + extra > width, !rows[rows.count - 1].items.isEmpty {
                rows.append(Row())
            }
            let added = rows[rows.count - 1].items.isEmpty ? size.width : size.width + spacing
            rows[rows.count - 1].items.append(index)
            rows[rows.count - 1].width += added
            rows[rows.count - 1].height = max(rows[rows.count - 1].height, size.height)
        }
        return rows.filter { !$0.items.isEmpty }
    }
}

// MARK: Screen 3 · Primeira orquestra

private struct SetupDemoStep: View {
    @Bindable var model: SetupWizardModel

    var body: some View {
        FilledScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if let written = model.written {
                    HStack(spacing: 10) {
                        LED(color: Theme.success, size: 7)
                        Text(writtenText(written))
                            .font(.system(size: 12.5))
                            .foregroundStyle(Theme.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .themePanel(radius: Theme.Radius.card, padding: 12, channel: Theme.success)
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text("Primeira orquestra")
                        .font(.system(size: 15, weight: .semibold))
                    Text("Para ver tudo funcionando sem arriscar um projeto seu, o Notchestra cria um repositório pequeno de demonstração e abre o compositor com um pedido pronto. Você confere o plano antes de qualquer agente começar.")
                        .font(Theme.bodyFont)
                        .foregroundStyle(Theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                VStack(alignment: .leading, spacing: 10) {
                    SilkLabel("Projeto")
                    HStack(spacing: 10) {
                        Image(systemName: "folder")
                            .foregroundStyle(Theme.textTertiary)
                        Text(ClaudeLimitsReview.path(model.demoURL))
                            .font(Theme.monoBody)
                        Spacer()
                        Text("Python · git")
                            .font(Theme.mono)
                            .foregroundStyle(Theme.textTertiary)
                    }
                    SetupFlow(spacing: 6) {
                        ForEach(DemoProject.files.map(\.path).filter { $0 != DemoProject.markerFile }, id: \.self) { path in
                            Text(path)
                                .font(Theme.mono)
                                .foregroundStyle(Theme.textSecondary)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(Theme.control.opacity(0.7), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                        }
                    }
                    Text("Uma lista de tarefas em linha de comando com 4 testes (python3 -m unittest), já com o primeiro commit. Se a pasta já for a demonstração, ela é reaproveitada como está.")
                        .font(.system(size: 11.5))
                        .foregroundStyle(Theme.textTertiary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .themePanel()

                VStack(alignment: .leading, spacing: 10) {
                    SilkLabel("Pedido")
                    Text(DemoProject.request)
                        .font(.system(size: 13))
                        .lineSpacing(Theme.bodyLineSpacing)
                        .foregroundStyle(Theme.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Theme.field, in: RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).strokeBorder(Theme.hairline))
                    Text("O maestro divide o pedido em tarefas, você aprova o plano e os agentes tocam no Palco.")
                        .font(.system(size: 11.5))
                        .foregroundStyle(Theme.textTertiary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .themePanel()

                if case .failed(let message) = model.demo {
                    Label(message, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(StatusColor.warning)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(24)
        }
    }

    private func writtenText(_ plan: SetupFiles.Plan) -> String {
        let base = "agents.json, routing.json e models.json gravados."
        guard let backup = plan.backupDirectory else { return base }
        return base + " Cópia do que existia em \(model.displayPath(backup))."
    }
}
