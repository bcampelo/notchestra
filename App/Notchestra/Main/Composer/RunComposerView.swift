import NotchestraCore
import SwiftUI

/// Composer of a new run, shown in the detail column. Replaces the old small form window.
/// Project, task, criteria, agents and rounds, saved templates, and ⌘↩ to start.
struct RunComposerView: View {
    @Bindable var model: ComposerModel
    /// Past runs, to suggest their folders as recent projects.
    var runs: [RunRecord] = []
    /// Limits, for the warning in the agents section.
    var usage: UsageModel?

    @State private var savingTemplate = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                header
                Picker("Modo", selection: $model.mode) {
                    Text("Execução simples").tag(ComposerModel.Mode.single)
                    Text("Orquestra").tag(ComposerModel.Mode.orchestra)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(maxWidth: 320)
                .help("Execução simples: um executor e um revisor. Orquestra: o maestro divide o pedido em tarefas para vários agentes.")
                ComposerProjectSection(model: model)
                if model.mode == .orchestra {
                    ComposerTaskSection(
                        task: $model.composer.task, characterCount: model.composer.taskCharacterCount, title: "Pedido",
                        placeholder: "Descreva o que você quer pronto. O maestro divide em tarefas, escolhe os agentes e mostra o plano antes de começar."
                    )
                    ComposerOrchestraSection(model: model)
                } else {
                    ComposerTaskSection(task: $model.composer.task, characterCount: model.composer.taskCharacterCount)
                    ComposerCriteriaSection(model: model)
                    ComposerAgentsSection(model: model, usage: usage)
                }
            }
            .padding(.horizontal, 32)
            .padding(.top, 28)
            .padding(.bottom, 24)
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { footer }
        .navigationTitle(model.mode == .orchestra ? "Nova orquestra" : "Nova execução")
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
        HStack(alignment: .firstTextBaseline, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text(model.mode == .orchestra ? "Nova orquestra" : "Nova execução")
                    .font(.largeTitle.weight(.semibold))
                Text(model.mode == .orchestra
                     ? "O maestro divide o pedido em tarefas, cada uma com um executor e um revisor. Você aprova o plano antes de começar."
                     : "Um agente executa a tarefa e outro revisa. Se reprovar, o feedback volta para quem executou.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 12)
            if model.mode == .single { templatesMenu }
        }
    }

    private var templatesMenu: some View {
        VStack(alignment: .trailing, spacing: 6) {
            Menu {
                if model.templates.isEmpty {
                    Text("Nenhum modelo salvo")
                } else {
                    Section("Carregar") {
                        ForEach(model.templates) { template in
                            Button(template.name) { model.loadTemplate(template) }
                        }
                    }
                }
                Divider()
                Button("Salvar como modelo…") { savingTemplate = true }
                    .disabled(model.composer.task.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                if !model.templates.isEmpty {
                    Menu("Apagar modelo") {
                        ForEach(model.templates) { template in
                            Button(template.name, role: .destructive) { model.deleteTemplate(template) }
                        }
                    }
                }
            } label: {
                Label("Modelos", systemImage: "square.stack")
            }
            .menuStyle(.button)
            .fixedSize()
            .help("Carregar ou salvar a combinação de tarefa, critérios, agentes e rodadas")

            if let name = model.loadedTemplate {
                Text("Modelo: \(name)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            if let error = model.templateError {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(StatusColor.failure)
                    .lineLimit(2)
                    .frame(maxWidth: 260, alignment: .trailing)
            }
        }
    }

    // MARK: Footer

    private var footer: some View {
        VStack(spacing: 0) {
            Divider()
            HStack(alignment: .center, spacing: 12) {
                statusMessage
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button {
                    model.start()
                } label: {
                    HStack(spacing: 8) {
                        Text(model.mode == .orchestra ? "Planejar" : "Iniciar")
                        Text("⌘↩").fontWeight(.regular).opacity(0.8)
                    }
                    .padding(.horizontal, 18)
                }
                .buttonStyle(ProminentSidebarButtonStyle())
                .keyboardShortcut(.return, modifiers: .command)
                .disabled(!model.canStart)
                .help(model.mode == .orchestra ? "Pedir o plano ao maestro (⌘↩)" : "Iniciar a execução (⌘↩)")
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 14)
        }
        .background(.bar)
    }

    @ViewBuilder
    private var statusMessage: some View {
        if model.isStarting {
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("Preparando…").foregroundStyle(.secondary)
            }
            .font(.callout)
        } else if let error = model.startError {
            Label {
                Text(error).lineLimit(4).textSelection(.enabled)
            } icon: {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(StatusColor.failure)
            }
            .font(.callout)
        } else if model.mode == .orchestra {
            orchestraStatus
        } else if let blocker = model.blockers.first(where: { !$0.isEmptyField && $0 != .checkingProject }) {
            Label {
                Text(blocker.message(agentName: model.run.agentName))
                    .lineLimit(2)
            } icon: {
                Image(systemName: "xmark.octagon.fill").foregroundStyle(StatusColor.failure)
            }
            .font(.callout)
        } else if let first = model.blockers.first {
            Text(first.message(agentName: model.run.agentName))
                .font(.callout)
                .foregroundStyle(.secondary)
        } else {
            Text("Tudo pronto.")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private var orchestraStatus: some View {
        if let blocker = model.orchestraBlockers.first(where: { !$0.isEmptyField && $0 != .checkingProject }) {
            Label {
                Text(blocker.message).lineLimit(3)
            } icon: {
                Image(systemName: "xmark.octagon.fill").foregroundStyle(StatusColor.failure)
            }
            .font(.callout)
        } else if let first = model.orchestraBlockers.first {
            Text(first.message)
                .font(.callout)
                .foregroundStyle(.secondary)
        } else {
            Text("Tudo pronto. O plano aparece para você aprovar antes de qualquer agente mexer no código.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .lineLimit(2)
        }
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
