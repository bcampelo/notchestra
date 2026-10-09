import SwiftUI

/// Asks the name of a new template (or of the one being updated).
struct SaveTemplateSheet: View {
    let suggestedName: String
    let hasProject: Bool
    let existingNames: [String]
    let onSave: (_ name: String, _ includingProject: Bool) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var includingProject = false

    private var trimmed: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var replaces: Bool { existingNames.contains { $0.lowercased() == trimmed.lowercased() } }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Salvar como modelo")
                    .font(.headline)
                Text("Guarda a tarefa, os critérios, os agentes e as rodadas para usar de novo.")
                    .font(.callout)
                    .foregroundStyle(Theme.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            VStack(alignment: .leading, spacing: 6) {
                TextField("Nome", text: $name, prompt: Text("Ex.: Corrigir bug com testes"))
                    .textFieldStyle(.roundedBorder)
                    .onSubmit(save)
                    .checkAnchor("template-name")
                if replaces {
                    Text("Já existe um modelo com esse nome. Ele será atualizado.")
                        .font(.caption)
                        .foregroundStyle(Theme.textTertiary)
                }
            }
            Toggle("Guardar também a pasta do projeto", isOn: $includingProject)
                .disabled(!hasProject)
                .checkAnchor("template-folder")
            HStack {
                Spacer()
                Button("Cancelar") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(replaces ? "Atualizar" : "Salvar", action: save)
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.borderedProminent)
                    .disabled(trimmed.isEmpty)
            }
        }
        .padding(20)
        .frame(width: 400)
        .onAppear { name = suggestedName }
    }

    private func save() {
        guard !trimmed.isEmpty else { return }
        onSave(trimmed, includingProject)
        dismiss()
    }
}
