import SwiftUI

/// The task card of the composer (`Compositor.dc.html`): a large editor in the system font, "TAREFA"
/// lit in amber with the border while it has focus, and the character count in SF Mono.
struct ComposerTaskSection: View {
    @Binding var task: String
    let characterCount: Int
    var title = "Tarefa"
    var placeholder = "Descreva o que o executor deve fazer. Contexto, arquivos envolvidos e o que não mexer ajudam."

    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            SilkLabel(title, color: focused ? Theme.accentText : nil)
                .accessibilityAddTraits(.isHeader)
            TextEditor(text: $task)
                .font(.system(size: 15))
                .lineSpacing(15 * 0.65 - 4)
                .foregroundStyle(Theme.textPrimary)
                .scrollContentBackground(.hidden)
                .focused($focused)
                .frame(minHeight: 200, idealHeight: 260, maxHeight: 420)
                .background(alignment: .topLeading) {
                    if task.isEmpty {
                        Text(placeholder)
                            .font(.system(size: 15))
                            .foregroundStyle(Theme.textLabel)
                            .padding(.horizontal, 5)
                            .allowsHitTesting(false)
                    }
                }
                .accessibilityLabel(title)
                .checkAnchor("task")
            HStack {
                Spacer()
                Text(characterCount == 1 ? "1 caractere" : "\(characterCount.formatted()) caracteres")
                    .font(.system(size: 11.5, design: .monospaced))
                    .foregroundStyle(Theme.textLabel)
                    .accessibilityLabel("\(characterCount) caracteres")
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 18)
        .themePanel(radius: Theme.Radius.panel, padding: nil, background: Theme.card, channel: focused ? Theme.accent : nil)
    }
}
