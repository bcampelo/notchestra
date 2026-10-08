import NotchestraCore
import SwiftUI

/// Editable list of acceptance criteria, one per row. Return adds a row below; pasting a list splits it.
struct ComposerCriteriaSection: View {
    @Bindable var model: ComposerModel

    @FocusState private var focusedRow: Int?

    private var criteria: [String] { model.composer.criteria }

    var body: some View {
        DetailPanel(title: "Critérios de aceite", systemImage: "checklist") {
            let count = model.composer.filledCriteria.count
            Text(count == 0 ? "Opcional" : count == 1 ? "1 critério" : "\(count) critérios")
                .font(.caption)
                .foregroundStyle(.secondary)
        } content: {
            VStack(spacing: 0) {
                ForEach(criteria.indices, id: \.self) { index in
                    if index > 0 { Divider().padding(.leading, 40) }
                    row(index)
                }
            }
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color(nsColor: .textBackgroundColor))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.1), lineWidth: 0.5)
            )

            HStack {
                Button {
                    focusedRow = model.composer.addCriterion()
                } label: {
                    Label("Adicionar critério", systemImage: "plus")
                }
                .checkAnchor("add-criterion")
                Spacer()
                Text("O revisor confere cada critério antes de aprovar.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func row(_ index: Int) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "checkmark.circle")
                .foregroundStyle(.tertiary)
                .frame(width: 18)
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
            .focused($focusedRow, equals: index)
            .onSubmit { focusedRow = model.composer.addCriterion(after: index) }
            .accessibilityLabel("Critério \(index + 1)")
            .checkAnchor("criterion:\(index)")

            Button {
                model.composer.removeCriterion(at: index)
                if focusedRow == index { focusedRow = nil }
            } label: {
                Image(systemName: "minus.circle.fill")
                    .foregroundStyle(.secondary)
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
    }
}
