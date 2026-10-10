import NotchestraCore
import SwiftUI

/// Ajustes > Proteção do projeto: folders that agent tools create on their own (not checked, not
/// committed) and lock files a build rewrites (put back after the reviewer, without failing it).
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
            SilkLabel("Caminhos que as ferramentas reescrevem")
        } footer: {
            VStack(alignment: .leading, spacing: 4) {
                Text("Um por linha, relativo ao projeto, vale em qualquer subpasta. Pasta termina com /: o revisor pode mexer nela sem ser reprovado, e os commits das rodadas e os merges da orquestra não a incluem. Arquivo sem /, como os de lock: se o revisor reescrever, o arquivo volta como estava e a revisão segue com um aviso. As mudanças do executor nesses arquivos entram no commit.")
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
