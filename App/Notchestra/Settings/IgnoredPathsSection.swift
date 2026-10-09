import NotchestraCore
import SwiftUI

/// Ajustes > Proteção do projeto: folders that agent tools create on their own, which the reviewer
/// guard does not check and the runs do not commit.
struct IgnoredPathsSection: View {
    @Bindable var model: IgnoredPathsModel
    @FocusState private var focused: Bool

    var body: some View {
        Section {
            TextEditor(text: $model.text)
                .font(.system(.body, design: .monospaced))
                .autocorrectionDisabled()
                .scrollContentBackground(.hidden)
                .frame(minHeight: 54)
                .fixedSize(horizontal: false, vertical: true)
                .focused($focused)
                .onChange(of: focused) { _, isFocused in
                    if !isFocused { model.save() }
                }
                .accessibilityLabel("Caminhos ignorados, um por linha")
            HStack(spacing: 8) {
                Spacer()
                Button("Restaurar padrão") { model.restoreDefault() }
                    .disabled(model.isDefault && !model.isModified)
                    .help("Volta para \(IgnoredPaths.standard.entries.joined(separator: ", "))")
                Button("Salvar") { model.save() }
                    .disabled(!model.isModified)
            }
        } header: {
            SilkLabel("Pastas de ferramentas dos agentes")
        } footer: {
            VStack(alignment: .leading, spacing: 4) {
                Text("Uma por linha, relativas ao projeto, valem em qualquer subpasta. Termine com / para pasta. O revisor pode criar ou mudar esses caminhos sem ser reprovado, e os commits das rodadas e os merges da orquestra não os incluem.")
                    .foregroundStyle(Theme.textTertiary)
                if !model.droppedLines.isEmpty {
                    Label {
                        Text("Sem curingas: \(model.droppedLines.joined(separator: ", ")) não será usado.")
                            .foregroundStyle(Theme.textPrimary)
                    } icon: {
                        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(StatusColor.warning)
                    }
                }
            }
        }
    }
}
