import NotchestraCore
import SwiftUI

/// Editable list of acceptance criteria, one per row. Return adds a row below; pasting a list splits it.
struct ComposerCriteriaSection: View {
    @Bindable var model: ComposerModel

    @FocusState private var focusedRow: Int?

    private var criteria: [String] { model.composer.criteria }

    var body: some View {
        DetailPanel(title: "Critérios de aceite") {
            let count = model.composer.filledCriteria.count
            Text(count == 0 ? "opcional" : "\(count)")
                .font(Theme.mono)
                .foregroundStyle(Theme.textLabel)
                .accessibilityLabel(count == 0 ? "Opcional" : count == 1 ? "1 critério" : "\(count) critérios")
        } content: {
            VStack(spacing: 6) {
                ForEach(criteria.indices, id: \.self) { index in
                    row(index)
                        .cascadeItem(index)
                }
            }
            .cascadeList(id: 0)

            HStack {
                Button {
                    focusedRow = model.composer.addCriterion()
                } label: {
                    Text("+ Adicionar critério")
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.accentText)
                }
                .buttonStyle(.plain)
                .checkAnchor("add-criterion")
                Spacer()
                Text("O revisor confere cada critério antes de aprovar.")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.textLabel)
            }
            .padding(.top, 2)
        }
    }

    private func row(_ index: Int) -> some View {
        HStack(spacing: 10) {
            Text(String(format: "%02d", index + 1))
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(Theme.textLabel)
                .accessibilityHidden(true)
            TextField(
                "Critério \(index + 1)",
                text: Binding(
                    get: { model.composer.criteria.indices.contains(index) ? model.composer.criteria[index] : "" },
                    set: { model.composer.setCriterion($0, at: index) }
                ),
                prompt: Text(index == 0 ? "Ex.: os testes passam sem falhas" : "Outro critério")
            )
            .textFieldStyle(.plain)
            .font(.system(size: 13))
            .foregroundStyle(Theme.textPrimary)
            .focused($focusedRow, equals: index)
            .onSubmit { focusedRow = model.composer.addCriterion(after: index) }
            .accessibilityLabel("Critério \(index + 1)")
            .checkAnchor("criterion:\(index)")

            Button {
                model.composer.removeCriterion(at: index)
                if focusedRow == index { focusedRow = nil }
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Theme.textLabel)
            }
            .buttonStyle(.borderless)
            .help("Remover critério")
            .accessibilityLabel("Remover critério \(index + 1)")
            .checkAnchor("remove:\(index)")
            .opacity(criteria.count == 1 && criteria[index].isEmpty ? 0 : 1)
            .disabled(criteria.count == 1 && criteria[index].isEmpty)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(Theme.window, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(focusedRow == index ? Theme.accent.opacity(0.5) : Theme.hairline, lineWidth: 1)
        )
    }
}
