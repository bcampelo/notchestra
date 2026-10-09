import NotchestraCore
import SwiftUI

/// Approval mode of the score: the routed plan, editable (agents, title, kind, criteria,
/// dependencies, remove and add), with the maestro's `why` and the router's reason on each card.
/// Rules in `ScoreEditor`.
struct ScoreApprovalView: View {
    @Bindable var model: MainWindowModel
    let state: OrchestraState
    let request: ApprovalRequest

    @State private var editor: ScoreEditor?
    @State private var selectedId: String?

    private var orchestras: OrchestraModel { model.orchestras }
    private var catalog: AgentCatalog? { model.run.catalog }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            NoticeBox(
                systemImage: "hand.raised.fill", color: StatusColor.warning,
                text: "Confira o plano antes de qualquer agente mexer no código. Troque agentes, edite, remova ou adicione tarefas e aprove."
            )
            if let editor {
                ScrollView(.horizontal) {
                    ScoreGraphView(score: editor.score, state: nil, cardHeight: 214) { task in
                        EditableScoreCard(
                            task: task, catalog: catalog, agentName: model.run.agentName,
                            isSelected: selectedId == task.id, hasProblems: !editor.blockers(for: task.id).isEmpty,
                            onSelect: { selectedId = task.id },
                            onTitle: { self.editor?.setTitle($0, for: task.id) },
                            onKind: { self.editor?.setKind($0, for: task.id) },
                            onExecutor: { self.editor?.setExecutor($0, for: task.id) },
                            onReviewer: { self.editor?.setReviewer($0, for: task.id) },
                            onRemove: {
                                self.editor?.removeTask(task.id)
                                if selectedId == task.id { selectedId = nil }
                            }
                        )
                    }
                    .padding(.vertical, 6)
                    .padding(.horizontal, 2)
                }
                if let id = selectedId, let task = editor.score.task(id: id) {
                    TaskInspector(
                        task: task, others: editor.score.tasks.filter { $0.id != id }, problems: editor.blockers(for: id),
                        agentName: model.run.agentName,
                        onDescription: { self.editor?.setDescription($0, for: id) },
                        onCriteria: { self.editor?.setCriteria($0, for: id) },
                        onComplexity: { self.editor?.setComplexity($0, for: id) },
                        onDependencies: { self.editor?.setDependencies($0, for: id) }
                    )
                    .id(id)
                }
                footer(editor)
            }
        }
        .onAppear(perform: load)
        .onChange(of: request.id) { _, _ in load() }
    }

    private func load() {
        guard let score = state.score else { return }
        editor = ScoreEditor(score: score, router: orchestras.router)
        selectedId = orchestras.initialPlanSelection
    }

    private func footer(_ editor: ScoreEditor) -> some View {
        HStack(alignment: .center, spacing: 12) {
            if let blocker = editor.blockers.first {
                Label(blocker.message(agentName: model.run.agentName), systemImage: "xmark.octagon.fill")
                    .foregroundStyle(StatusColor.failure)
                    .font(.callout)
                    .lineLimit(2)
            } else if let error = orchestras.lastError {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(StatusColor.failure)
                    .font(.callout)
                    .lineLimit(2)
            } else {
                Text(editor.isModified ? "Plano editado. As tarefas que você não escolheu foram roteadas de novo." : "\(editor.score.tasks.count) tarefas prontas.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 12)
            Button {
                let id = self.editor?.addTask(after: selectedId)
                selectedId = id
            } label: {
                Label("Adicionar tarefa", systemImage: "plus")
            }
            .help("Nova tarefa depois da selecionada")
            if editor.isModified {
                Button("Desfazer edições") {
                    self.editor?.revert()
                    selectedId = nil
                }
            }
            Button("Recusar", role: .destructive) {
                orchestras.respond(to: request, option: OrchestraApprovals.PlanOption.cancel, channel: "window")
            }
            .help("Não rodar este plano. Nada é criado.")
            Button {
                orchestras.approvePlan(editor.isModified ? editor.score : nil, channel: "window")
            } label: {
                HStack(spacing: 8) {
                    Text("Aprovar plano")
                    Text("⌘↩").fontWeight(.regular).opacity(0.8)
                }
                .padding(.horizontal, 14)
            }
            .buttonStyle(ProminentSidebarButtonStyle())
            .keyboardShortcut(.return, modifiers: .command)
            .disabled(!editor.canApprove)
            .help("Começar as tarefas (⌘↩)")
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.primary.opacity(0.035)))
    }
}

/// One task in approval mode.
struct EditableScoreCard: View {
    let task: ScoreTask
    let catalog: AgentCatalog?
    let agentName: (String) -> String
    let isSelected: Bool
    let hasProblems: Bool
    let onSelect: () -> Void
    let onTitle: (String) -> Void
    let onKind: (TaskKind) -> Void
    let onExecutor: (String) -> Void
    let onReviewer: (String) -> Void
    let onRemove: () -> Void

    @State private var title = ""
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text(task.label)
                    .font(.caption.monospaced().weight(.semibold))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Menu {
                    ForEach(TaskKind.allCases, id: \.self) { kind in
                        Button(kind.title) { onKind(kind) }
                    }
                } label: {
                    Text("\(task.kind.title) · \(task.complexity)")
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .font(.caption2)
                .help("Tipo e complexidade (o roteador usa os dois)")
                Spacer(minLength: 4)
                Button(action: onRemove) {
                    Image(systemName: "trash")
                }
                .buttonStyle(.borderless)
                .foregroundStyle(.secondary)
                .help("Remover a tarefa (sai das dependências das outras)")
                .accessibilityLabel("Remover \(task.id.uppercased())")
            }
            TextField("Título da tarefa", text: $title)
                .textFieldStyle(.plain)
                .font(.callout.weight(.semibold))
                .onSubmit { onTitle(title) }
                .onChange(of: title) { _, value in onTitle(value) }
            agentMenu(title: "Executor", selected: task.executor, action: onExecutor)
            agentMenu(title: "Revisor", selected: task.reviewer, action: onReviewer)
            // Why the maestro suggested the agent, then why the router picked these two.
            if let why = task.why {
                Text("\(Text("Maestro:").fontWeight(.semibold)) \(why)")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                    .help("Maestro: \(why)")
            }
            if let routing = task.routing {
                Text("\(Text("Roteador:").fontWeight(.semibold)) \(routing.text(agentName: agentName))")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(task.why == nil ? 3 : 2)
                    .fixedSize(horizontal: false, vertical: true)
                    .help(routing.text(agentName: agentName))
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(colorScheme == .dark ? Color(white: 0.2) : Color.white)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(hasProblems ? StatusColor.failure : (isSelected ? Color.accentColor : Color.primary.opacity(0.1)),
                              lineWidth: hasProblems || isSelected ? 1.5 : 0.5)
        )
        .shadow(color: .black.opacity(colorScheme == .dark ? 0.3 : 0.06), radius: 3, y: 1)
        .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .onTapGesture(perform: onSelect)
        .onAppear { title = task.title }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(task.label), \(task.title)")
    }

    private func agentMenu(title: String, selected: String?, action: @escaping (String) -> Void) -> some View {
        let name = selected.map(agentName) ?? "Escolher"
        let model = selected.flatMap { id in catalog?.agents.first { $0.id == id }?.model }
        return HStack(spacing: 6) {
            AgentLED(color: selected.map { Color(agentId: $0, catalog: catalog) } ?? .secondary, isOn: false, isLit: selected != nil)
            // Borderless menus draw only one text of the label: keep it a single string.
            Menu {
                ForEach(catalog?.agents ?? []) { agent in
                    Button(agent.model.map { "\(agent.name) (\($0))" } ?? agent.name) { action(agent.id) }
                }
            } label: {
                Text((title == "Revisor" ? "revisa: " : "faz: ") + name + (model.map { " · \($0)" } ?? ""))
            }
            .menuStyle(.borderlessButton)
            .fixedSize(horizontal: false, vertical: true)
            .foregroundStyle(selected == nil ? StatusColor.failure : .primary)
        }
        .font(.caption)
        .lineLimit(1)
        .help("Trocar o \(title.lowercased())")
    }
}

/// Description, criteria, complexity and dependencies of the selected task.
struct TaskInspector: View {
    let task: ScoreTask
    let others: [ScoreTask]
    let problems: [ScoreEditor.Blocker]
    let agentName: (String) -> String
    let onDescription: (String) -> Void
    let onCriteria: (String) -> Void
    let onComplexity: (Int) -> Void
    let onDependencies: ([String]) -> Void

    @State private var description = ""
    @State private var criteria = ""

    var body: some View {
        DetailPanel(title: "\(task.id.uppercased()) · \(task.title.isEmpty ? "Sem título" : task.title)", systemImage: "square.and.pencil") {
            ForEach(Array(problems.enumerated()), id: \.offset) { _, problem in
                Label(problem.message(agentName: agentName), systemImage: "xmark.octagon.fill")
                    .foregroundStyle(StatusColor.failure)
                    .font(.callout)
            }
            Grid(alignment: .topLeading, horizontalSpacing: 20, verticalSpacing: 12) {
                GridRow {
                    Text("Descrição").foregroundStyle(.secondary)
                    editor($description, minHeight: 60)
                        .onChange(of: description) { _, value in onDescription(value) }
                }
                GridRow {
                    Text("Critérios").foregroundStyle(.secondary)
                    VStack(alignment: .leading, spacing: 4) {
                        editor($criteria, minHeight: 70)
                            .onChange(of: criteria) { _, value in onCriteria(value) }
                        Text("Um por linha. O revisor só aprova quando todos são atendidos.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                GridRow {
                    Text("Complexidade").foregroundStyle(.secondary)
                    Picker("Complexidade", selection: Binding(get: { task.complexity }, set: onComplexity)) {
                        Text("1 · pequena").tag(1)
                        Text("2 · média").tag(2)
                        Text("3 · difícil").tag(3)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(maxWidth: 340)
                }
                if !others.isEmpty {
                    GridRow {
                        Text("Depende de").foregroundStyle(.secondary)
                        FlowToggles(others: others, selected: Set(task.dependsOn)) { id, on in
                            var deps = task.dependsOn.filter { $0 != id }
                            if on { deps.append(id) }
                            onDependencies(deps)
                        }
                    }
                }
            }
            .font(.callout)
        }
        .onAppear {
            description = task.description
            criteria = task.criteria.joined(separator: "\n")
        }
    }

    private func editor(_ text: Binding<String>, minHeight: CGFloat) -> some View {
        TextEditor(text: text)
            .font(.callout)
            .scrollContentBackground(.hidden)
            .padding(6)
            .frame(minHeight: minHeight, maxHeight: 160)
            .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color(nsColor: .textBackgroundColor)))
            .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.5))
    }
}

private struct FlowToggles: View {
    let others: [ScoreTask]
    let selected: Set<String>
    let onChange: (String, Bool) -> Void

    var body: some View {
        HStack(spacing: 8) {
            ForEach(others) { other in
                Toggle(isOn: Binding(get: { selected.contains(other.id) }, set: { onChange(other.id, $0) })) {
                    Text(other.id.uppercased()).font(.callout.monospaced())
                }
                .toggleStyle(.button)
                .help(other.title)
            }
        }
    }
}

/// Decisions the live orchestra waits for besides the plan: a failed task, the final review.
struct OrchestraDecisionsPanel: View {
    let requests: [ApprovalRequest]
    let onRespond: (ApprovalRequest, String) -> Void

    var body: some View {
        ForEach(requests) { request in
            DetailPanel(title: title(request), systemImage: "exclamationmark.triangle.fill") {
                Text(request.detail)
                    .font(.callout)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                HStack {
                    Spacer()
                    ForEach(request.options) { option in
                        Button(role: option.role == .destructive ? .destructive : nil) {
                            onRespond(request, option.id)
                        } label: {
                            Text(label(option.id))
                        }
                        .keyboardShortcut(option.role == .primary ? .defaultAction : nil)
                    }
                }
            }
        }
    }

    private func title(_ request: ApprovalRequest) -> String {
        switch request.kind {
        case .taskFailed: "\((request.context["taskId"] ?? "Tarefa").uppercased()) falhou e precisa de decisão"
        case .finalReviewRejected: "A revisão final não aprovou"
        case .planApproval: "Plano pronto"
        }
    }

    private func label(_ option: String) -> String {
        switch option {
        case OrchestraApprovals.TaskOption.retry: "Tentar com outro agente"
        case OrchestraApprovals.TaskOption.skip: "Pular tarefa"
        case OrchestraApprovals.FinalOption.accept: "Manter o resultado"
        case OrchestraApprovals.FinalOption.anotherWave: "Mais uma onda"
        default: "Cancelar tudo"
        }
    }
}

extension ScoreEditor.Blocker {
    func message(agentName: (String) -> String) -> String {
        switch self {
        case .missingExecutor(let id): "\(id.uppercased()) está sem executor."
        case .missingReviewer(let id): "\(id.uppercased()) está sem revisor."
        case .sameAgent(let id): "\(id.uppercased()) tem o mesmo agente executando e revisando."
        case .unknownAgent(let id, let agent): "\(id.uppercased()) usa '\(agent)', que não está no agents.json."
        case .score(let problem):
            switch problem {
            case .noTasks: "O plano ficou sem tarefas."
            case .emptyId(let position): "A tarefa \(position) está sem id."
            case .duplicatedId(let id): "O id \(id.uppercased()) aparece mais de uma vez."
            case .emptyTitle(let id): "\(id.uppercased()) está sem título."
            case .invalidComplexity(let id, _): "\(id.uppercased()) tem complexidade fora de 1 a 3."
            case .unknownDependency(let id, let dep): "\(id.uppercased()) depende de \(dep.uppercased()), que não existe."
            case .dependsOnItself(let id): "\(id.uppercased()) depende de si mesma."
            case .cycle(let ids): "Dependência circular: " + ids.map { $0.uppercased() }.joined(separator: " → ") + "."
            }
        }
    }
}
