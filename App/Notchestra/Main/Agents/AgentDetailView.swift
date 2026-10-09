import NotchestraCore
import SwiftUI

/// Detail of one agent: executable and version, the test button, and the editable fields.
struct AgentDetailView: View {
    @Bindable var model: AgentsModel
    let agent: AgentDefinition

    var body: some View {
        FilledScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header
                AgentExecutablePanel(model: model, agent: agent)
                AgentTestPanel(model: model, agent: agent)
                AgentEditorPanel(model: model, agent: agent)
            }
            .padding(.horizontal, 32)
            .padding(.top, 28)
            .padding(.bottom, 32)
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity)
        }
        .navigationTitle(agent.name)
    }

    private var header: some View {
        let health = model.health(of: agent.id)
        return HStack(alignment: .center, spacing: 16) {
            AgentBadge(name: agent.name, size: 52, isWorking: health == .testing)
            VStack(alignment: .leading, spacing: 4) {
                Text(agent.name)
                    .font(Theme.titleFont)
                    .tracking(Theme.titleTracking)
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
                HStack(spacing: 8) {
                    Text(agent.id)
                        .font(.system(.callout, design: .monospaced))
                        .foregroundStyle(Theme.textTertiary)
                        .textSelection(.enabled)
                        .help("O id identifica o agente nas execuções e nos modelos. Para mudar, edite o agents.json.")
                    Text("·").foregroundStyle(Theme.textLabel)
                    HealthPill(health: health)
                }
            }
            Spacer(minLength: 12)
            Menu {
                Button("Abrir no editor") { model.openInEditor() }
                Button("Mostrar no Finder") { model.showInFinder() }
            } label: {
                Label("agents.json", systemImage: "doc.text")
            } primaryAction: {
                model.openInEditor()
            }
            .menuStyle(.button)
            .buttonStyle(.themeSecondary)
            .fixedSize()
            .help("Abrir o agents.json no editor de texto")
        }
    }
}

/// Status capsule: icon and short text in the status color.
private struct HealthPill: View {
    let health: AgentHealth

    var body: some View {
        StatePill(text: health.title, color: health.color)
    }
}

/// Where the executable is and which version it reports.
private struct AgentExecutablePanel: View {
    @Bindable var model: AgentsModel
    let agent: AgentDefinition

    var body: some View {
        DetailPanel(title: "Executável", systemImage: "terminal") {
            Button {
                model.refreshStatus()
            } label: {
                Image(systemName: "arrow.clockwise")
            }
            .buttonStyle(.borderless)
            .help("Procurar de novo")
            .accessibilityLabel("Procurar o executável de novo")
        } content: {
            Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 16, verticalSpacing: 10) {
                GridRow {
                    rowLabel("Situação")
                    availabilityView
                }
                GridRow {
                    rowLabel("Versão")
                    versionView
                }
                GridRow {
                    rowLabel("Comando")
                    Text(AgentDraft(agent).commandLine)
                        .font(.system(.callout, design: .monospaced))
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private func rowLabel(_ text: String) -> some View {
        Text(text)
            .foregroundStyle(Theme.textTertiary)
            .gridColumnAlignment(.trailing)
    }

    @ViewBuilder
    private var availabilityView: some View {
        switch model.availability[agent.id] {
        case .installed(let path):
            VStack(alignment: .leading, spacing: 3) {
                Label("Encontrado", systemImage: "checkmark.circle.fill")
                    .labelStyle(TintedIconLabelStyle(color: StatusColor.success))
                Text((path as NSString).abbreviatingWithTildeInPath)
                    .font(.system(.callout, design: .monospaced))
                    .foregroundStyle(Theme.textTertiary)
                    .textSelection(.enabled)
                    .help(path)
            }
        case .notFound:
            VStack(alignment: .leading, spacing: 3) {
                Label("\(agent.executable) não foi encontrado no PATH", systemImage: "xmark.circle.fill")
                    .labelStyle(TintedIconLabelStyle(color: StatusColor.failure))
                Text("Instale a CLI ou informe o caminho completo no campo Executável abaixo.")
                    .font(.callout)
                    .foregroundStyle(Theme.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        case nil:
            Searching()
        }
    }

    @ViewBuilder
    private var versionView: some View {
        switch model.versions[agent.id] ?? .checking {
        case .checking:
            Searching()
        case .none:
            Text(model.availability[agent.id] == .notFound ? "—" : "Não informada (sem --version)")
                .foregroundStyle(Theme.textTertiary)
        case .version(let version):
            Text(version)
                .font(.system(.callout, design: .monospaced))
                .textSelection(.enabled)
        }
    }
}

/// "Testar": a short prompt and whether the agent answered.
private struct AgentTestPanel: View {
    @Bindable var model: AgentsModel
    let agent: AgentDefinition

    var body: some View {
        let isTesting = model.testing.contains(agent.id)
        DetailPanel(title: "Teste", systemImage: "checkmark.seal") {
            HStack(alignment: .center, spacing: 16) {
                Text("Manda um prompt curto pedindo só \"OK\", numa pasta temporária vazia. Gasta alguns tokens. Espera no máximo \(min(agent.timeoutSeconds, AgentCheck.timeoutLimit)) s.")
                    .font(.callout)
                    .foregroundStyle(Theme.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if isTesting {
                    Button("Parar") { model.cancelTest(agent.id) }
                        .buttonStyle(.themeDanger)
                        .help("Parar o teste")
                } else {
                    Button {
                        model.test(agent.id)
                    } label: {
                        Label("Testar", systemImage: "play.fill")
                    }
                    .buttonStyle(.themeSecondary)
                    .help("Testar se o agente responde")
                }
            }

            if isTesting {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Esperando a resposta de \(agent.name)…")
                        .foregroundStyle(Theme.textTertiary)
                }
                .font(.callout)
            } else if let record = model.tests[agent.id] {
                TestResultBox(record: record, executable: agent.executable)
            }
            if model.isModified(agent) && !isTesting {
                Text("O teste usa a versão salva no agents.json, não as alterações abaixo.")
                    .font(.caption)
                    .foregroundStyle(Theme.textTertiary)
            }
        }
    }
}

private struct TestResultBox: View {
    let record: AgentsModel.TestRecord
    let executable: String

    var body: some View {
        let result = record.result
        let color = result.succeeded ? StatusColor.success : StatusColor.failure
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: result.succeeded ? "checkmark.circle.fill" : "xmark.octagon.fill")
                    .foregroundStyle(color)
                    .accessibilityHidden(true)
                Text(result.title)
                    .font(.callout.weight(.semibold))
                Spacer(minLength: 8)
                TimelineView(.periodic(from: .now, by: 30)) { context in
                    Text(Formatters.relative(record.date, now: context.date))
                        .font(.caption)
                        .foregroundStyle(Theme.textTertiary)
                }
            }
            if let detail = result.detail {
                Text(detail)
                    .font(result.succeeded || isMessage(result) ? .system(.callout, design: .monospaced) : .callout)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.leading, 28)
            }
            if let hint = result.hint(executable: executable) {
                Text(hint)
                    .font(.callout)
                    .foregroundStyle(Theme.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.leading, 28)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(color.opacity(0.1)))
        .accessibilityElement(children: .combine)
    }

    /// The agent's own words are shown in monospace; explanations written by the app are not.
    private func isMessage(_ result: AgentCheck.Result) -> Bool {
        switch result {
        case .failed(_, let message), .emptyAnswer(let message): message != nil
        default: false
        }
    }
}

private struct Searching: View {
    var body: some View {
        HStack(spacing: 6) {
            ProgressView().controlSize(.mini)
            Text("Procurando…").foregroundStyle(Theme.textTertiary)
        }
    }
}

/// Label with the icon in a status color and the title in the primary color.
struct TintedIconLabelStyle: LabelStyle {
    let color: Color

    func makeBody(configuration: Configuration) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            configuration.icon.foregroundStyle(color)
            configuration.title
        }
    }
}
