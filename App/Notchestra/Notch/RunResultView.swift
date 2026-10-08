import NotchestraCore
import SwiftUI

/// End of the run: short approved/rejected animation. Hidden by `RunViewModel` after a few seconds.
struct RunResultView: View {
    let viewModel: RunViewModel

    @State private var appeared = false

    private var state: RunState { viewModel.state }

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: state.resultSymbol)
                .font(.system(size: 30, weight: .medium))
                .foregroundStyle(state.tone?.color ?? .secondary)
                .symbolEffect(.bounce, value: appeared)
                .scaleEffect(appeared ? 1 : 0.6)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(state.resultTitle)
                    .font(.headline)
                if let subtitle = state.resultSubtitle {
                    Text(subtitle)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
        .contentShape(Rectangle())
        .onTapGesture { viewModel.dismissResult() }
        .onAppear {
            withAnimation(.spring(duration: 0.45, bounce: 0.45)) { appeared = true }
        }
    }
}

extension RunState.Tone {
    var color: Color {
        switch self {
        case .success: .green
        case .failure: .red
        case .neutral: .secondary
        }
    }
}
