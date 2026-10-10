import NotchestraCore
import SwiftUI

/// Orchestra settings of the composer: maestro, tasks at the same time, rounds per task and whether
/// the plan is approved without asking.
struct ComposerOrchestraSection: View {
    @Bindable var model: ComposerModel

    var body: some View {
        DetailPanel(title: "Orquestra", systemImage: "music.quarternote.3") {
            HeaderIconButton(systemImage: "arrow.clockwise", label: "Procurar os agentes de novo", help: "Procurar os agentes de novo") {
                model.refreshAvailability()
            }
        } content: {
            HStack(spacing: 8) {
                if let maestro = model.maestro {
                    AgentLED(color: Color(agentId: maestro, catalog: model.catalog), isOn: true)
                    Text("Maestro").foregroundStyle(Theme.textTertiary)
                    Text(model.run.agentName(maestro)).fontWeight(.medium)
                    if let modelName = model.catalog?.agents.first(where: { $0.id == maestro })?.model {
                        Text(modelName).font(.callout.monospaced()).foregroundStyle(Theme.textTertiary)
                    }
                } else {
                    Image(systemName: "xmark.octagon.fill").foregroundStyle(StatusColor.failure)
                    Text("Nenhum maestro disponível").foregroundStyle(Theme.textTertiary)
                }
                Spacer()
            }
            Text("Os agentes de cada tarefa vêm do routing.json, pelo tipo e pela complexidade, pulando quem não está instalado ou passou de 80% da cota. Você vê e pode trocar no plano.")
                .font(.system(size: 11.5))
                .foregroundStyle(Theme.textTertiary)
                .fixedSize(horizontal: false, vertical: true)

            Rectangle().fill(Theme.hairline).frame(height: 1)

            stepperRow(
                title: "Tarefas ao mesmo tempo", subtitle: "Cada uma num worktree próprio.",
                value: model.orchestra.maxParallel, range: OrchestraDraft.parallelRange
            ) { model.orchestra.maxParallel = $0 }

            stepperRow(
                title: "Rodadas por tarefa", subtitle: "Executor e revisor até aprovar ou chegar no limite.",
                value: model.orchestra.maxRounds, range: OrchestraDraft.roundsRange
            ) { model.orchestra.maxRounds = $0 }

            Rectangle().fill(Theme.hairline).frame(height: 1)

            testsRow

            Rectangle().fill(Theme.hairline).frame(height: 1)

            Toggle(isOn: $model.orchestra.autoApprove) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Aprovar o plano sem perguntar").font(.system(size: 13))
                    Text("Também decide sozinho quando uma tarefa falha: tenta outro agente uma vez e depois pula.")
                        .font(.system(size: 11.5))
                        .foregroundStyle(Theme.textTertiary)
                }
            }
            .toggleStyle(.switch)
        }
    }

    /// The test gate: on or off, and the command (typed, or the one found in the folder).
    @ViewBuilder
    private var testsRow: some View {
        Toggle(isOn: $model.orchestra.runTests) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Rodar os testes antes da revisão final").font(.system(size: 13))
                Text("No branch de integração. Se falharem, uma onda de correção tenta resolver; depois você decide.")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .toggleStyle(.switch)
        if model.orchestra.runTests {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 10) {
                    Text("Comando").foregroundStyle(Theme.textSecondary)
                    TextField("Comando de testes", text: $model.orchestra.testCommand, prompt: Text(placeholder))
                        .textFieldStyle(.roundedBorder)
                        .font(Theme.monoBody)
                        .accessibilityLabel("Comando de testes do projeto")
                        .help("Vazio usa o comando detectado. O que você digitar fica salvo para esta pasta e roda com /bin/sh -c.")
                }
                Text(testsNote)
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var placeholder: String {
        model.detectedTestCommand?.display ?? "sem testes detectados"
    }

    private var testsNote: String {
        if model.orchestra.configuredTestCommand != nil { return "Comando digitado, salvo para esta pasta." }
        guard model.hasDetectedTests else { return "Procurando os testes do projeto…" }
        if let detected = model.detectedTestCommand {
            return "Detectado em \(detected.detectedFrom ?? "o projeto"). Digite outro para trocar."
        }
        return "Sem testes detectados: a orquestra mostra “sem testes” e segue."
    }

    private func stepperRow(
        title: String, subtitle: String, value: Int, range: ClosedRange<Int>, set: @escaping (Int) -> Void
    ) -> some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(subtitle).font(.system(size: 11.5)).foregroundStyle(Theme.textTertiary)
            }
            Spacer()
            RoundStepper(value: Binding(get: { value }, set: set), range: range, label: title)
        }
    }
}
