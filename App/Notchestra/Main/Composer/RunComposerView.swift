import NotchestraCore
import SwiftUI

/// Composer of a new run (`Compositor.dc.html`), in place of the list and the detail. On the left the
/// project, the task and the criteria; on the right the desk with the executor and the reviewer, the
/// rounds, the saved templates, the limit warnings and the start button. ⌘↩ starts, Esc closes.
struct RunComposerView: View {
    @Bindable var model: ComposerModel
    /// Past runs, to suggest their folders as recent projects.
    var runs: [RunRecord] = []
    /// Limits, for the agent cards and the warnings.
    var usage: UsageModel?
    /// Esc: back to the run that was on screen. Nil hides the hint.
    var onClose: (() -> Void)?

    @State private var savingTemplate = false

    private var isOrchestra: Bool { model.mode == .orchestra }

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            header
            HStack(alignment: .top, spacing: 20) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        ComposerProjectSection(model: model)
                        if isOrchestra {
                            ComposerTaskSection(
                                task: $model.composer.task, characterCount: model.composer.taskCharacterCount, title: "Pedido",
                                placeholder: "Descreva o que você quer pronto. O maestro divide em tarefas, escolhe os agentes e mostra o plano antes de começar."
                            )
                        } else {
                            ComposerTaskSection(task: $model.composer.task, characterCount: model.composer.taskCharacterCount)
                            ComposerCriteriaSection(model: model)
                        }
                    }
                    .padding(.bottom, 4)
                }
                .scrollIndicators(.automatic)
                .frame(maxWidth: .infinity)

                VStack(alignment: .leading, spacing: 16) {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 16) {
                            if isOrchestra {
                                ComposerOrchestraSection(model: model)
                            } else {
                                ComposerAgentsSection(model: model, usage: usage)
                                if !model.templates.isEmpty || model.templateError != nil { templates }
                            }
                        }
                    }
                    .scrollIndicators(.automatic)
                    footer
                }
                .frame(width: 380)
            }
        }
        .padding(.horizontal, 36)
        .padding(.top, 28)
        .padding(.bottom, 24)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Theme.window.ignoresSafeArea())
        .navigationTitle(isOrchestra ? "Nova orquestra" : "Nova execução")
        .onAppear { model.prepare(runs: runs) }
        .onChange(of: model.run.state.phase) { _, phase in model.runPhaseChanged(phase) }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in
            // The user may have committed in a terminal meanwhile.
            model.checkProject()
        }
        .sheet(isPresented: $savingTemplate) {
            SaveTemplateSheet(
                suggestedName: model.loadedTemplate ?? "",
                hasProject: !model.composer.directory.isEmpty,
                existingNames: model.templates.map(\.name)
            ) { name, includingProject in
                model.saveTemplate(named: name, includingProject: includingProject)
            }
        }
    }

    // MARK: Header

    private var header: some View {
        HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text(isOrchestra ? "Nova orquestra" : "Nova execução")
                    .font(.system(size: 26, weight: .bold))
                    .tracking(-0.02 * 26)
                    .foregroundStyle(Theme.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                Text(isOrchestra
                     ? "O maestro divide o pedido em tarefas, cada uma com um executor e um revisor. Você aprova o plano antes de começar."
                     : "Escreva a tarefa e escolha os canais. Se o revisor reprovar, o feedback volta para quem executou.")
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 12)
            VStack(alignment: .trailing, spacing: 8) {
                HStack(spacing: 6) {
                    FilterChip(title: "Execução simples", isSelected: !isOrchestra) { model.mode = .single }
                    FilterChip(title: "Orquestra", isSelected: isOrchestra) { model.mode = .orchestra }
                }
                .help("Execução simples: um executor e um revisor. Orquestra: o maestro divide o pedido em tarefas para vários agentes.")
                Text(onClose == nil ? "⌘↩ para iniciar" : "⌘↩ para iniciar · esc para fechar")
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(Theme.textLabel)
            }
            if let onClose {
                Button("Fechar", action: onClose)
                    .keyboardShortcut(.cancelAction)
                    .frame(width: 0, height: 0)
                    .opacity(0)
                    .accessibilityHidden(true)
            }
        }
    }

    // MARK: Templates

    /// "MODELOS SALVOS": one chip per template (click loads, the menu deletes), the loaded one amber.
    private var templates: some View {
        DetailPanel(title: "Modelos salvos") {
            VStack(alignment: .leading, spacing: 8) {
                FlowLayout(spacing: 6) {
                    ForEach(model.templates) { template in
                        TemplateChip(name: template.name, isLoaded: model.loadedTemplate == template.name) {
                            model.loadTemplate(template)
                        }
                        .contextMenu {
                            Button("Apagar modelo", role: .destructive) { model.deleteTemplate(template) }
                        }
                    }
                }
                if let error = model.templateError {
                    Text(error)
                        .font(.system(size: 11.5))
                        .foregroundStyle(Theme.dangerText)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    // MARK: Footer

    private var footer: some View {
        VStack(alignment: .leading, spacing: 10) {
            statusMessage
                .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 10) {
                Button {
                    model.start()
                } label: {
                    HStack(spacing: 8) {
                        Text(isOrchestra ? "Planejar orquestra" : "Iniciar execução")
                        Text("⌘↩").font(.system(size: 12, weight: .medium, design: .monospaced)).opacity(0.6)
                    }
                    .font(.system(size: 14, weight: .bold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 5)
                }
                .buttonStyle(.themePrimary)
                .keyboardShortcut(.return, modifiers: .command)
                .disabled(!model.canStart)
                .help(isOrchestra ? "Pedir o plano ao maestro (⌘↩)" : "Iniciar a execução (⌘↩)")
                if !isOrchestra {
                    Button {
                        savingTemplate = true
                    } label: {
                        Text("Salvar modelo").padding(.vertical, 5)
                    }
                    .buttonStyle(.themeSecondary)
                    .disabled(model.composer.task.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .help("Salvar a tarefa, os critérios, os agentes e as rodadas como modelo")
                }
            }
            if isOrchestra {
                Button {
                    model.converse()
                } label: {
                    Label("Conversar com o maestro", systemImage: "bubble.left.and.text.bubble.right")
                        .lineLimit(1)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 5)
                }
                .buttonStyle(.themeSecondary)
                .disabled(!model.canConverse)
                .help("Abrir o maestro num terminal para montar o plano conversando. O pedido pode ficar vazio.")
            }
        }
    }

    @ViewBuilder
    private var statusMessage: some View {
        if model.isStarting {
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                FooterText("Preparando…")
            }
        } else if let error = model.startError {
            FooterText(error, symbol: "exclamationmark.triangle.fill", color: Theme.dangerText)
                .textSelection(.enabled)
        } else if isOrchestra {
            orchestraStatus
        } else if let blocker = model.blockers.first(where: { !$0.isEmptyField && $0 != .checkingProject }) {
            FooterText(blocker.message(agentName: model.run.agentName), symbol: "xmark.octagon.fill", color: Theme.dangerText)
        } else if let first = model.blockers.first {
            FooterText(first.message(agentName: model.run.agentName))
        } else {
            FooterText("Tudo pronto.")
        }
    }

    @ViewBuilder
    private var orchestraStatus: some View {
        if let blocker = model.orchestraBlockers.first(where: { !$0.isEmptyField && $0 != .checkingProject }) {
            FooterText(blocker.message, symbol: "xmark.octagon.fill", color: Theme.dangerText)
        } else if let first = model.orchestraBlockers.first {
            FooterText(first.message)
        } else {
            FooterText("Tudo pronto. O plano aparece para você aprovar antes de qualquer agente mexer no código.")
        }
    }
}

/// One line of the footer: quiet text, or a reason in red with its symbol.
private struct FooterText: View {
    let text: String
    var symbol: String?
    var color: Color = Theme.textTertiary

    init(_ text: String, symbol: String? = nil, color: Color = Theme.textTertiary) {
        self.text = text
        self.symbol = symbol
        self.color = color
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            if let symbol {
                Image(systemName: symbol).foregroundStyle(color).accessibilityHidden(true)
            }
            Text(text)
                .foregroundStyle(symbol == nil ? Theme.textTertiary : Theme.textPrimary)
                .lineLimit(4)
                .fixedSize(horizontal: false, vertical: true)
        }
        .font(.system(size: 12))
    }
}

/// A saved template: amber outline when it is the one loaded.
private struct TemplateChip: View {
    let name: String
    let isLoaded: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(name)
                .font(.system(size: 12))
                .foregroundStyle(isLoaded ? Theme.accentText : Theme.textSecondary)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .overlay(Capsule().strokeBorder(isLoaded ? Theme.accent.opacity(0.45) : Theme.buttonBorder, lineWidth: 1))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .help(isLoaded ? "Modelo carregado" : "Carregar o modelo \(name)")
        .accessibilityAddTraits(isLoaded ? .isSelected : [])
    }
}

/// Lays chips in rows, wrapping when the width ends.
struct FlowLayout: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = rows(width: proposal.width ?? .infinity, subviews: subviews)
        let height = rows.map(\.height).reduce(0, +) + spacing * CGFloat(max(0, rows.count - 1))
        let width = rows.map(\.width).max() ?? 0
        return CGSize(width: proposal.width ?? width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in rows(width: bounds.width, subviews: subviews) {
            var x = bounds.minX
            for index in row.indices {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += row.height + spacing
        }
    }

    private struct Row {
        var indices: [Int] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    private func rows(width: CGFloat, subviews: Subviews) -> [Row] {
        var rows: [Row] = [Row()]
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            if !rows[rows.count - 1].indices.isEmpty, rows[rows.count - 1].width + spacing + size.width > width {
                rows.append(Row())
            }
            var row = rows[rows.count - 1]
            row.width += (row.indices.isEmpty ? 0 : spacing) + size.width
            row.height = max(row.height, size.height)
            row.indices.append(index)
            rows[rows.count - 1] = row
        }
        return rows.filter { !$0.indices.isEmpty }
    }
}

extension OrchestraDraft.Blocker {
    var message: String {
        switch self {
        case .orchestraInProgress: "Já existe uma orquestra em andamento. Espere terminar ou cancele."
        case .missingDirectory: "Escolha a pasta do projeto."
        case .missingRequest: "Descreva o pedido."
        case .checkingProject: "Verificando a pasta do projeto…"
        case .project(let state): state.blockingMessage ?? ""
        case .noMaestro: "Nenhum maestro disponível. Confira maestro no routing.json e os agentes instalados."
        case .invalidRouting(let reason): "routing.json tem um problema: \(reason)"
        }
    }
}
