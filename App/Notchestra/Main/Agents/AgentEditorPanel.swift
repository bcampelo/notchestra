import NotchestraCore
import SwiftUI

/// Editable fields of an agent, with the problems under each field and Save (⌘S) / Revert.
/// Validation is `AgentDraft` (core); saving is `AgentCatalogFile`.
struct AgentEditorPanel: View {
    @Bindable var model: AgentsModel
    let agent: AgentDefinition

    private var draft: AgentDraft { model.draft(for: agent) }

    private func binding(_ keyPath: WritableKeyPath<AgentDraft, String>) -> Binding<String> {
        Binding(
            get: { model.draft(for: agent)[keyPath: keyPath] },
            set: { value in
                var draft = model.draft(for: agent)
                draft[keyPath: keyPath] = value
                model.update(draft)
            }
        )
    }

    private var format: Binding<AgentDraft.OutputFormat> {
        Binding(
            get: { model.draft(for: agent).outputFormat },
            set: { value in
                var draft = model.draft(for: agent)
                draft.outputFormat = value
                model.update(draft)
            }
        )
    }

    private var color: Binding<Color> {
        Binding(
            get: { Theme.channel(model.draft(for: agent).channel) },
            set: { value in
                guard let hex = NSColor(value).hexValue else { return }
                setColor(AgentChannel(hex: hex).hexString)
            }
        )
    }

    private func setColor(_ text: String) {
        var draft = model.draft(for: agent)
        draft.colorText = text
        model.update(draft)
    }

    var body: some View {
        DetailPanel(title: "Configuração", systemImage: "slider.horizontal.3") {
            if model.isModified(agent) {
                Text("Alterações não salvas")
                    .font(.caption)
                    .foregroundStyle(Theme.textTertiary)
            }
        } content: {
            Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 16, verticalSpacing: 18) {
                FieldRow("Nome", problems: draft.problems(for: .name)) {
                    TextField("Nome", text: binding(\.name))
                        .textFieldStyle(.roundedBorder)
                }
                FieldRow("Cor", hint: colorHint, problems: draft.problems(for: .color)) {
                    colorControls
                }
                FieldRow("Executável", hint: "Nome no PATH (como claude) ou caminho completo.", problems: draft.problems(for: .executable)) {
                    TextField("Executável", text: binding(\.executable))
                        .textFieldStyle(.roundedBorder)
                        .font(.system(.body, design: .monospaced))
                }
                FieldRow(
                    "Argumentos",
                    hint: "Um por linha, sem aspas. {prompt} é trocado pelo texto que o agente recebe.",
                    problems: draft.problems(for: .arguments)
                ) {
                    CodeEditor(text: binding(\.argumentsText), minHeight: 112, label: "Argumentos")
                }
                FieldRow("Tempo limite", problems: draft.problems(for: .timeout)) {
                    HStack(spacing: 8) {
                        TextField("Segundos", text: binding(\.timeoutText))
                            .textFieldStyle(.roundedBorder)
                            .monospacedDigit()
                            .frame(width: 90)
                        Text("segundos").foregroundStyle(Theme.textTertiary)
                    }
                }
                FieldRow("Saída", hint: outputHint, problems: []) {
                    Picker("Saída", selection: format) {
                        Text("Texto").tag(AgentDraft.OutputFormat.text)
                        Text("JSON").tag(AgentDraft.OutputFormat.json)
                        Text("Stream JSON").tag(AgentDraft.OutputFormat.streamJSON)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .fixedSize()
                }
                if draft.outputFormat != .text {
                    FieldRow("Texto em", hint: draft.outputFormat == .streamJSON ? "Chave com a resposta no evento result. Ex.: result." : "Chave com a resposta. Ex.: result.", problems: draft.problems(for: .textPath)) {
                        pathField(\.textPath, placeholder: "result")
                    }
                    FieldRow("Erro em", hint: "Opcional. Chave que vale true quando a CLI falhou. Ex.: is_error.", problems: draft.problems(for: .errorPath)) {
                        pathField(\.errorPath, placeholder: "is_error")
                    }
                    FieldRow(
                        "Negados em",
                        hint: "Opcional. Lista de comandos que a CLI recusou. Ex.: permission_denials.",
                        problems: draft.problems(for: .permissionDenialsPath)
                    ) {
                        pathField(\.permissionDenialsPath, placeholder: "permission_denials")
                    }
                }
                FieldRow("Ambiente", hint: "Opcional. NOME=valor, um por linha.", problems: draft.problems(for: .environment)) {
                    CodeEditor(text: binding(\.environmentText), minHeight: 52, label: "Variáveis de ambiente")
                    let missing = AgentEnvironmentSuggestion.missing(in: draft.environment)
                    if !missing.isEmpty {
                        EnvironmentSuggestionBox(entries: missing) {
                            model.update(AgentEnvironmentSuggestion.applying(to: model.draft(for: agent)))
                        }
                    }
                }
            }

            Divider()
            footer
        }
    }

    /// The MASTER palette, a free picker, the hex and "Padrão".
    private var colorControls: some View {
        HStack(spacing: 10) {
            ForEach(AgentChannel.defaults, id: \.hex) { channel in
                let selected = draft.color != nil && draft.channel == channel
                Button {
                    setColor(channel.hexString)
                } label: {
                    LED(color: Theme.channel(channel), isOn: selected, size: 14)
                        .overlay(Circle().fill(Theme.channel(channel)).opacity(selected ? 0 : 1))
                        .padding(3)
                        .overlay(Circle().strokeBorder(selected ? Theme.textPrimary.opacity(0.6) : .clear, lineWidth: 1.5))
                }
                .buttonStyle(.plain)
                .help("Usar \(channel.hexString)")
                .accessibilityLabel("Cor \(channel.hexString)")
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
            ColorPicker("Outra cor", selection: color, supportsOpacity: false)
                .labelsHidden()
                .help("Escolher outra cor")
            TextField(AgentChannel.defaultOf(agent).hexString, text: binding(\.colorText))
                .textFieldStyle(.roundedBorder)
                .font(.system(.body, design: .monospaced))
                .frame(width: 96)
                .accessibilityLabel("Cor em hexadecimal")
            Button("Padrão") { setColor("") }
                .buttonStyle(.theme(.secondary, size: .small))
                .disabled(draft.colorText.isEmpty)
                .help("Voltar para a cor padrão do agente")
        }
    }

    private var colorHint: String {
        let fallback = AgentChannel.defaultOf(agent).hexString
        return draft.colorText.isEmpty
            ? "Cor do canal no LED, no medidor e no rótulo do agente. Usando a padrão, \(fallback)."
            : "Cor do canal no LED, no medidor e no rótulo do agente. Padrão é \(fallback)."
    }

    private var outputHint: String {
        switch draft.outputFormat {
        case .json: "A CLI imprime JSON e o texto da resposta fica numa chave."
        case .streamJSON: "A CLI imprime um evento JSON por linha. O terminal mostra o que o agente faz enquanto trabalha, e a resposta sai do último evento result."
        case .text: "O texto que a CLI imprime é a resposta."
        }
    }

    private func pathField(_ keyPath: WritableKeyPath<AgentDraft, String>, placeholder: String) -> some View {
        TextField(placeholder, text: binding(keyPath))
            .textFieldStyle(.roundedBorder)
            .font(.system(.body, design: .monospaced))
            .frame(maxWidth: 280)
    }

    private var footer: some View {
        HStack(spacing: 12) {
            footerMessage
                .frame(maxWidth: .infinity, alignment: .leading)
            Button("Desfazer") { model.revert(agent.id) }
                .buttonStyle(.themeSecondary)
                .disabled(model.drafts[agent.id] == nil)
                .help("Voltar ao que está salvo no agents.json")
            Button {
                model.save(agent.id)
            } label: {
                Text("Salvar").padding(.horizontal, 14)
            }
            .buttonStyle(.themePrimary)
            .keyboardShortcut("s")
            .disabled(!model.canSave(agent))
            .help("Salvar no agents.json (⌘S)")
        }
    }

    @ViewBuilder
    private var footerMessage: some View {
        if let error = model.saveErrors[agent.id] {
            Label {
                Text(error).lineLimit(4).textSelection(.enabled)
            } icon: {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(StatusColor.failure)
            }
            .font(.callout)
        } else if model.isModified(agent) && !draft.isValid {
            let count = draft.problems.count
            Label(count == 1 ? "Corrija 1 campo para salvar." : "Corrija \(count) problemas para salvar.", systemImage: "xmark.octagon.fill")
                .labelStyle(TintedIconLabelStyle(color: StatusColor.failure))
                .font(.callout)
        } else if model.justSaved == agent.id {
            Label("Salvo no agents.json", systemImage: "checkmark.circle.fill")
                .labelStyle(TintedIconLabelStyle(color: StatusColor.success))
                .font(.callout)
        } else {
            Text((model.url.path as NSString).abbreviatingWithTildeInPath)
                .font(.caption)
                .foregroundStyle(Theme.textTertiary)
                .lineLimit(1)
                .truncationMode(.middle)
        }
    }
}

/// Label on the left (trailing aligned), the control, a hint and the problems of the field in red.
private struct FieldRow<Control: View>: View {
    let title: String
    let hint: String?
    let problems: [AgentDraft.Problem]
    @ViewBuilder var control: Control

    init(_ title: String, hint: String? = nil, problems: [AgentDraft.Problem], @ViewBuilder control: () -> Control) {
        self.title = title
        self.hint = hint
        self.problems = problems
        self.control = control()
    }

    var body: some View {
        GridRow {
            Text(title)
                .gridColumnAlignment(.trailing)
            VStack(alignment: .leading, spacing: 5) {
                control
                ForEach(Array(problems.enumerated()), id: \.offset) { _, problem in
                    Label(problem.message, systemImage: "exclamationmark.circle.fill")
                        .labelStyle(TintedIconLabelStyle(color: StatusColor.failure))
                        .font(.caption)
                        .foregroundStyle(StatusColor.failure)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let hint {
                    Text(hint)
                        .font(.caption)
                        .foregroundStyle(Theme.textTertiary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .contain)
            .accessibilityLabel(title)
        }
    }
}

/// Variables the default agents.json has and this agent does not. "Adicionar" only changes the
/// draft; the user's agents.json changes when they save.
private struct EnvironmentSuggestionBox: View {
    let entries: [AgentEnvironmentSuggestion.Entry]
    let add: () -> Void

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: "lightbulb")
                .foregroundStyle(Theme.textTertiary)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text("Sugestão: \(entries.map { "\($0.key)=\($0.value)" }.joined(separator: ", "))")
                    .font(.system(.callout, design: .monospaced))
                Text("Evita que testes Python deixem __pycache__/ no projeto. Sem isso, um revisor que roda os testes é reprovado por alterar arquivos e o executor commita os .pyc.")
                    .font(.caption)
                    .foregroundStyle(Theme.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Button("Adicionar", action: add)
                .buttonStyle(.theme(.secondary, size: .small))
                .help("Adicionar ao ambiente. O agents.json só muda quando você salvar.")
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Theme.textPrimary.opacity(0.05)))
        .accessibilityElement(children: .combine)
    }
}

/// Multi-line monospaced field with a text field look.
private struct CodeEditor: View {
    @Binding var text: String
    let minHeight: CGFloat
    let label: String

    var body: some View {
        TextEditor(text: $text)
            .font(.system(.body, design: .monospaced))
            .scrollContentBackground(.hidden)
            .autocorrectionDisabled()
            .padding(.horizontal, 4)
            .padding(.vertical, 5)
            .frame(minHeight: minHeight)
            .fixedSize(horizontal: false, vertical: true)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(Theme.field)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(Theme.textPrimary.opacity(0.15), lineWidth: 0.5)
            )
            .accessibilityLabel(label)
    }
}
