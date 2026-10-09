import SwiftUI

/// Large multi-line task editor in the system font, with a character count.
struct ComposerTaskSection: View {
    @Binding var task: String
    let characterCount: Int
    var title = "Tarefa"
    var placeholder = "Descreva o que o executor deve fazer. Contexto, arquivos envolvidos e o que não mexer ajudam."

    @FocusState private var focused: Bool

    var body: some View {
        DetailPanel(title: title, systemImage: "text.alignleft") {
            Text(characterCount == 1 ? "1 caractere" : "\(characterCount.formatted()) caracteres")
                .font(.caption)
                .foregroundStyle(.secondary)
                .monospacedDigit()
                .accessibilityLabel("\(characterCount) caracteres")
        } content: {
            TextEditor(text: $task)
                .font(.body)
                .lineSpacing(3)
                .scrollContentBackground(.hidden)
                .focused($focused)
                .padding(.horizontal, 8)
                .padding(.vertical, 10)
                .frame(minHeight: 180, idealHeight: 220, maxHeight: 420)
                .background(alignment: .topLeading) {
                    if task.isEmpty {
                        Text(placeholder)
                            .font(.body)
                            .foregroundStyle(.tertiary)
                            .padding(.horizontal, 13)
                            .padding(.vertical, 10)
                            .allowsHitTesting(false)
                    }
                }
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Color(nsColor: .textBackgroundColor))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(focused ? Color.accentColor.opacity(0.6) : Color.primary.opacity(0.1), lineWidth: focused ? 2 : 0.5)
                )
                .accessibilityLabel("Tarefa")
                .checkAnchor("task")
        }
    }
}
