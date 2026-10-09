import NotchestraCore
import SwiftUI

/// Orchestra settings of the composer: maestro, tasks at the same time, rounds per task and whether
/// the plan is approved without asking.
struct ComposerOrchestraSection: View {
    @Bindable var model: ComposerModel

    var body: some View {
        DetailPanel(title: "Orquestra", systemImage: "music.quarternote.3") {
            Button {
                model.refreshAvailability()
            } label: {
                Image(systemName: "arrow.clockwise")
            }
            .buttonStyle(.borderless)
            .help("Procurar os agentes de novo")
            .accessibilityLabel("Procurar os agentes de novo")
        } content: {
            HStack(spacing: 8) {
                if let maestro = model.maestro {
                    AgentLED(color: Color(agentId: maestro, catalog: model.catalog), isOn: true)
                    Text("Maestro").foregroundStyle(.secondary)
                    Text(model.run.agentName(maestro)).fontWeight(.medium)
                    if let modelName = model.catalog?.agents.first(where: { $0.id == maestro })?.model {
                        Text(modelName).font(.callout.monospaced()).foregroundStyle(.secondary)
                    }
                } else {
                    Image(systemName: "xmark.octagon.fill").foregroundStyle(StatusColor.failure)
                    Text("Nenhum maestro disponível").foregroundStyle(.secondary)
                }
                Spacer()
            }
            Text("Os agentes de cada tarefa vêm do routing.json, pelo tipo e pela complexidade, pulando quem não está instalado ou passou de 80% da cota. Você vê e pode trocar no plano.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            Divider()

            stepperRow(
                title: "Tarefas ao mesmo tempo", subtitle: "Cada uma num worktree próprio.",
                value: model.orchestra.maxParallel, range: OrchestraDraft.parallelRange
            ) { model.orchestra.maxParallel = $0 }

            stepperRow(
                title: "Rodadas por tarefa", subtitle: "Executor e revisor até aprovar ou chegar no limite.",
                value: model.orchestra.maxRounds, range: OrchestraDraft.roundsRange
            ) { model.orchestra.maxRounds = $0 }

            Divider()

            Toggle(isOn: $model.orchestra.autoApprove) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Aprovar o plano sem perguntar")
                    Text("Também decide sozinho quando uma tarefa falha: tenta outro agente uma vez e depois pula.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .toggleStyle(.switch)
        }
    }

    private func stepperRow(
        title: String, subtitle: String, value: Int, range: ClosedRange<Int>, set: @escaping (Int) -> Void
    ) -> some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(subtitle).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Text("\(value)")
                .font(.title3.weight(.semibold))
                .monospacedDigit()
                .frame(minWidth: 24)
            Stepper(title, value: Binding(get: { value }, set: set), in: range)
                .labelsHidden()
        }
    }
}
