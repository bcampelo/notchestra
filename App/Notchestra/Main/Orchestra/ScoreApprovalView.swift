import NotchestraCore
import SwiftUI

/// Approval mode of the score. Opens lean (`PlanSummaryView`: totals and one row per task, with
/// Aprovar plano and Editar); Editar opens the full editor: the routed plan as cards, editable
/// (agents, title, kind, criteria, dependencies, remove and add), with the maestro's `why` and the
/// router's reason on each card. Both edit the same `ScoreEditor`.
struct ScoreApprovalView: View {
    @Bindable var model: MainWindowModel
    let state: OrchestraState
    let request: ApprovalRequest

    @State private var editor: ScoreEditor?
    @State private var selectedId: String?
    @State private var isEditing = false
    @State private var expanded: Set<String> = []

    private var orchestras: OrchestraModel { model.orchestras }
    private var catalog: AgentCatalog? { model.run.catalog }

    var body: some View {
        // A stack, not a Group: with no editor yet the Group is empty and `onAppear` never fires.
        VStack(alignment: .leading, spacing: 0) {
            if isEditing {
                fullEditor
            } else if let editor {
                VStack(alignment: .leading, spacing: 16) {
                    PlanSummaryView(
                        score: editor.score,
                        overview: PlanOverview(score: editor.score, maxParallel: orchestras.maxParallel, speed: orchestras.speed(of:)),
                        catalog: catalog, agentName: model.run.agentName, maxParallel: orchestras.maxParallel,
                        problems: { editor.blockers(for: $0) }, expanded: $expanded,
                        onExecutor: { agent, id in self.editor?.setExecutor(agent, for: id) },
                        onReviewer: { agent, id in self.editor?.setReviewer(agent, for: id) }
                    )
                    leanFooter(editor)
                }
            }
        }
        .onAppear(perform: load)
        .onChange(of: request.id) { _, _ in load() }
    }

    private var fullEditor: some View {
        VStack(alignment: .leading, spacing: 16) {
            NoticeBox(
                systemImage: "hand.raised.fill", color: Theme.accentText,
                text: "Confira o plano antes de qualquer agente mexer no código. Troque agentes, edite, remova ou adicione tarefas e aprove."
            )
            if let editor {
                PlanCostStrip(score: editor.score, catalog: catalog, agentName: model.run.agentName)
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
                    // Grows from the card picked above (`entrada`).
                    .entranceTransition(from: .top)
                }
                footer(editor)
            }
        }
        .themeAnimation(.entrada, value: selectedId)
    }

    private func load() {
        guard let score = state.score else { return }
        editor = ScoreEditor(score: score, router: orchestras.router)
        selectedId = orchestras.initialPlanSelection
        isEditing = orchestras.initialPlanEditing
        expanded = orchestras.initialPlanExpanded
    }

    /// The first problem or the plan's state, then Recusar, Editar and Aprovar plano.
    private func leanFooter(_ editor: ScoreEditor) -> some View {
        HStack(alignment: .center, spacing: 12) {
            status(editor)
            Spacer(minLength: 12)
            Button("Recusar", role: .destructive) {
                orchestras.respond(to: request, option: OrchestraApprovals.PlanOption.cancel, channel: "window")
            }
            .buttonStyle(.borderless)
            .foregroundStyle(Theme.dangerText)
            .help("Não rodar este plano. Nada é criado.")
            Button {
                isEditing = true
            } label: {
                Label("Editar", systemImage: "square.and.pencil")
            }
            .buttonStyle(.themeSecondary)
            .help("Abrir a edição completa: textos, critérios, tipo, complexidade, dependências e tarefas")
            approveButton(editor)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .themePanel(radius: Theme.Radius.tile, padding: nil, background: Theme.card)
    }

    @ViewBuilder
    private func status(_ editor: ScoreEditor) -> some View {
        if let blocker = editor.blockers.first {
            Label(blocker.message(agentName: model.run.agentName), systemImage: "xmark.octagon.fill")
                .foregroundStyle(Theme.dangerText)
                .font(Theme.bodyFont)
                .lineLimit(2)
        } else if let error = orchestras.lastError {
            Label(error, systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(Theme.dangerText)
                .font(Theme.bodyFont)
                .lineLimit(2)
        } else {
            HStack(spacing: 10) {
                SilkLabel("Plano")
                Text(editor.isModified ? "Editado. As tarefas que você não escolheu foram roteadas de novo." : "\(editor.score.tasks.count) tarefas prontas.")
                    .font(Theme.bodyFont)
                    .foregroundStyle(Theme.textSecondary)
            }
        }
    }

    private func approveButton(_ editor: ScoreEditor) -> some View {
        Button {
            orchestras.approvePlan(editor.isModified ? editor.score : nil, channel: "window")
        } label: {
            HStack(spacing: 8) {
                Text("Aprovar plano")
                Text("⌘↩").font(Theme.mono).opacity(0.6)
            }
            .padding(.horizontal, 6)
        }
        .buttonStyle(.themePrimary)
        .keyboardShortcut(.return, modifiers: .command)
        .disabled(!editor.canApprove)
        .help("Começar as tarefas (⌘↩)")
    }

    private func footer(_ editor: ScoreEditor) -> some View {
        HStack(alignment: .center, spacing: 12) {
            status(editor)
            Spacer(minLength: 12)
            Button {
                isEditing = false
            } label: {
                Label("Resumo", systemImage: "list.bullet")
            }
            .buttonStyle(.themeSecondary)
            .help("Voltar ao resumo do plano (as edições ficam)")
            Button {
                let id = self.editor?.addTask(after: selectedId)
                selectedId = id
            } label: {
                Label("Adicionar tarefa", systemImage: "plus")
            }
            .buttonStyle(.themeSecondary)
            .help("Nova tarefa depois da selecionada")
            if editor.isModified {
                Button("Desfazer edições") {
                    self.editor?.revert()
                    selectedId = nil
                }
                .buttonStyle(.themeSecondary)
            }
            Button("Recusar", role: .destructive) {
                orchestras.respond(to: request, option: OrchestraApprovals.PlanOption.cancel, channel: "window")
            }
            .buttonStyle(.themeDanger)
            .help("Não rodar este plano. Nada é criado.")
            approveButton(editor)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .themePanel(radius: Theme.Radius.tile, padding: nil, background: Theme.card)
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

    private func channelText(_ agent: String?) -> Color {
        agent.map { Theme.channelText(agentId: $0, catalog: catalog) } ?? Theme.dangerText
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                // Nobody plays yet: the LED is unlit, the label takes the executor's channel.
                LED(color: Theme.ledOff, isOn: false)
                SilkLabel(task.label, color: task.executor.map { Theme.channelText(agentId: $0, catalog: catalog) })
                Menu {
                    ForEach(TaskKind.allCases, id: \.self) { kind in
                        Button(kind.title) { onKind(kind) }
                    }
                } label: {
                    Text("\(task.kind.title) · \(task.complexity)")
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .font(.system(size: 11))
                .foregroundStyle(Theme.textTertiary)
                .help("Tipo e complexidade (o roteador usa os dois)")
                Spacer(minLength: 4)
                Button(action: onRemove) {
                    Image(systemName: "trash")
                        .font(.system(size: 11))
                }
                .buttonStyle(.borderless)
                .foregroundStyle(Theme.textLabel)
                .help("Remover a tarefa (sai das dependências das outras)")
                .accessibilityLabel("Remover \(task.id.uppercased())")
            }
            TextField("Título da tarefa", text: $title)
                .textFieldStyle(.plain)
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(Theme.textPrimary)
                .onSubmit { onTitle(title) }
                .onChange(of: title) { _, value in onTitle(value) }
            agentMenu(title: "Executor", selected: task.executor, action: onExecutor)
            agentMenu(title: "Revisor", selected: task.reviewer, action: onReviewer)
            // Why the maestro suggested the agent, then why the router picked these two.
            if let why = task.why {
                reason("Maestro", why, lines: 2)
            }
            if let routing = task.routing {
                reason("Roteador", routing.text(agentName: agentName), lines: task.why == nil ? 3 : 2)
            }
            Spacer(minLength: 0)
            if let estimate = task.estimate {
                HStack(spacing: 8) {
                    SilkLabel("Custo")
                    Text(CostFormat.estimate(estimate.costUSD, .portuguese))
                        .font(Theme.mono)
                        .foregroundStyle(Theme.textSecondary)
                    Spacer(minLength: 0)
                }
                .lineLimit(1)
                .help("Custo estimado da tarefa (executor e revisor). O detalhe fica no painel da tarefa.")
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .themePanel(radius: Theme.Radius.card, padding: nil, background: Theme.card)
        .overlay {
            if hasProblems || isSelected {
                shape.strokeBorder(hasProblems ? Theme.danger.opacity(0.7) : Theme.accent, lineWidth: 1.5)
            }
        }
        .contentShape(shape)
        .onTapGesture(perform: onSelect)
        .onAppear { title = task.title }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(task.label), \(task.title)")
    }

    private func reason(_ who: String, _ text: String, lines: Int) -> some View {
        (Text(who.uppercased() + "  ").font(.system(size: 9.5, weight: .semibold)).tracking(9.5 * 0.14).foregroundStyle(Theme.textLabel)
            + Text(text).font(.system(size: 11)).foregroundStyle(Theme.textTertiary))
            .lineSpacing(1.5)
            .lineLimit(lines)
            .fixedSize(horizontal: false, vertical: true)
            .help("\(who): \(text)")
    }

    private func agentMenu(title: String, selected: String?, action: @escaping (String) -> Void) -> some View {
        let name = selected.map(agentName) ?? "Escolher"
        let model = selected.flatMap { id in catalog?.agents.first { $0.id == id }?.model }
        return HStack(spacing: 6) {
            Text(title == "Revisor" ? "revisa" : "faz")
                .font(.system(size: 11))
                .foregroundStyle(Theme.textLabel)
                .frame(width: 38, alignment: .leading)
            // Borderless menus draw only one text of the label: keep it a single string.
            Menu {
                ForEach(catalog?.agents ?? []) { agent in
                    Button(agent.model.map { "\(agent.name) (\($0))" } ?? agent.name) { action(agent.id) }
                }
            } label: {
                Text(name + (model.map { " · \($0)" } ?? ""))
            }
            .menuStyle(.borderlessButton)
            .fixedSize(horizontal: false, vertical: true)
            .foregroundStyle(channelText(selected))
            .tint(channelText(selected))
        }
        .font(.system(size: 12, weight: .medium))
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
                    .foregroundStyle(Theme.dangerText)
                    .font(Theme.bodyFont)
            }
            Grid(alignment: .topLeading, horizontalSpacing: 20, verticalSpacing: 12) {
                GridRow {
                    fieldLabel("Descrição")
                    editor($description, minHeight: 60)
                        .onChange(of: description) { _, value in onDescription(value) }
                }
                GridRow {
                    fieldLabel("Critérios")
                    VStack(alignment: .leading, spacing: 4) {
                        editor($criteria, minHeight: 70)
                            .onChange(of: criteria) { _, value in onCriteria(value) }
                        Text("Um por linha. O revisor só aprova quando todos são atendidos.")
                            .font(.system(size: 11.5))
                            .foregroundStyle(Theme.textTertiary)
                    }
                }
                if let routing = task.routing {
                    // The whole reason; the card shows only its start.
                    GridRow {
                        fieldLabel("Roteador")
                        Text(routing.text(agentName: agentName))
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                            .textSelection(.enabled)
                    }
                }
                if let estimate = task.estimate {
                    GridRow {
                        fieldLabel("Custo")
                        VStack(alignment: .leading, spacing: 4) {
                            ForEach(estimate.parts, id: \.role) { part in
                                (Text(agentName(part.agentId)).foregroundStyle(Theme.textPrimary)
                                    + Text(part.role == .executor ? " faz: " : " revisa: ").foregroundStyle(Theme.textTertiary)
                                    + Text(part.text).foregroundStyle(Theme.textSecondary))
                                    .font(.system(size: 12))
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .textSelection(.enabled)
                    }
                }
                GridRow {
                    fieldLabel("Complexidade")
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
                        fieldLabel("Depende de")
                        FlowToggles(others: others, selected: Set(task.dependsOn)) { id, on in
                            var deps = task.dependsOn.filter { $0 != id }
                            if on { deps.append(id) }
                            onDependencies(deps)
                        }
                    }
                }
            }
            .font(Theme.bodyFont)
            .foregroundStyle(Theme.textPrimary)
        }
        .onAppear {
            description = task.description
            criteria = task.criteria.joined(separator: "\n")
        }
    }

    private func fieldLabel(_ text: String) -> some View {
        SilkLabel(text).padding(.top, 3)
    }

    private func editor(_ text: Binding<String>, minHeight: CGFloat) -> some View {
        TextEditor(text: text)
            .font(Theme.bodyFont)
            .foregroundStyle(Theme.textPrimary)
            .scrollContentBackground(.hidden)
            .padding(6)
            .frame(minHeight: minHeight, maxHeight: 160)
            .themeField()
    }
}

private struct FlowToggles: View {
    let others: [ScoreTask]
    let selected: Set<String>
    let onChange: (String, Bool) -> Void

    var body: some View {
        HStack(spacing: 8) {
            ForEach(others) { other in
                let isOn = selected.contains(other.id)
                FilterChip(title: other.id.uppercased(), isSelected: isOn) { onChange(other.id, !isOn) }
                    .help(other.title)
            }
        }
    }
}

/// Decisions the live orchestra waits for besides the plan (a failed task, the final review): an
/// amber panel with the detail and one button per choice, the main one in amber.
struct OrchestraDecisionsPanel: View {
    let requests: [ApprovalRequest]
    /// The last test gate, for "Os testes falham" (its line in Portuguese and the end of the output).
    var testResult: TestGateResult? = nil
    let onRespond: (ApprovalRequest, String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
        ForEach(requests) { request in
            DetailPanel(title: title(request), tint: Theme.accent, accessory: {
                StatePill(text: "Precisa de você", color: Theme.accentText, background: Theme.accent.opacity(0.14), dot: false)
            }) {
                Text(request.kind == .testsFailed ? (testResult?.text ?? request.detail) : request.detail)
                    .font(Theme.bodyFont)
                    .lineSpacing(Theme.bodyLineSpacing)
                    .foregroundStyle(Theme.textPrimary)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                if request.kind == .testsFailed, let tail = testResult?.outputTail.suffix(8), !tail.isEmpty {
                    TestOutputTail(lines: Array(tail))
                }
                HStack(spacing: 8) {
                    Spacer()
                    ForEach(request.options) { option in
                        Button(role: option.role == .destructive ? .destructive : nil) {
                            onRespond(request, option.id)
                        } label: {
                            Text(label(option.id))
                        }
                        .buttonStyle(.theme(style(option.role)))
                        .keyboardShortcut(option.role == .primary ? .defaultAction : nil)
                    }
                }
            }
            // A new decision grows from the top of the panel area (`entrada`).
            .entranceTransition(from: .top)
        }
        }
        .themeAnimation(.entrada, value: requests.map(\.id))
    }

    private func style(_ role: ApprovalRequest.Option.Role) -> ThemeButtonStyle.Kind {
        switch role {
        case .primary: .primary
        case .destructive: .danger
        default: .secondary
        }
    }

    private func title(_ request: ApprovalRequest) -> String {
        switch request.kind {
        case .taskFailed: "\((request.context["taskId"] ?? "Tarefa").uppercased()) falhou e precisa de decisão"
        case .finalReviewRejected: "A revisão final não aprovou"
        case .testsFailed: "Os testes falham no branch de integração"
        case .planApproval: "Plano pronto"
        }
    }

    private func label(_ option: String) -> String {
        switch option {
        case OrchestraApprovals.TaskOption.retry: "Tentar com outro agente"
        case OrchestraApprovals.TaskOption.skip: "Pular tarefa"
        case OrchestraApprovals.TaskOption.takeOver: "Assumir"
        case OrchestraApprovals.FinalOption.accept: "Manter o resultado"
        case OrchestraApprovals.FinalOption.anotherWave: "Mais uma onda"
        case OrchestraApprovals.TestsOption.proceed: "Seguir mesmo assim"
        default: "Cancelar tudo"
        }
    }
}

/// The last lines of the tests, in the always dark terminal of the MASTER.
struct TestOutputTail: View {
    let lines: [String]

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                Text(line.isEmpty ? " " : line)
                    .font(Theme.logFont)
                    .foregroundStyle(Theme.logText)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.terminal, in: RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).strokeBorder(Theme.terminalBorder, lineWidth: 1))
        .textSelection(.enabled)
        .accessibilityLabel("Fim da saída dos testes")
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
