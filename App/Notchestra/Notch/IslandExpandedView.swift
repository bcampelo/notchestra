import NotchestraCore
import SwiftUI

/// Content of the expanded island: run details on hover, the result at the end, the limits with no
/// run, or the compact layout on Macs without a notch.
struct IslandExpandedView: View {
    let viewModel: RunViewModel
    let presentation: IslandPresentation
    var usage: UsageModel?

    var body: some View {
        content
            .padding(.top, presentation.hasNotch ? 4 : 0)
            .checkAnchor("island")
            // The notch is drawn black to blend with the hardware; keep text legible in light mode too.
            .environment(\.colorScheme, presentation.hasNotch ? .dark : colorScheme)
    }

    @Environment(\.colorScheme) private var colorScheme

    @ViewBuilder
    private var content: some View {
        switch presentation.mode {
        case .result:
            RunResultView(viewModel: viewModel)
                .frame(width: 340, alignment: .leading)
                .opensWindowOnClick(viewModel)
                .transition(.blurReplace)
        case .compact:
            IslandCompactPill(viewModel: viewModel)
                .transition(.blurReplace)
        case .limits:
            if let usage {
                IslandLimitsView(usage: usage)
                    .frame(width: 300, alignment: .leading)
                    .transition(.blurReplace)
            }
        case .orchestraApproval, .orchestraExpanded, .orchestraResult:
            IslandOrchestraView(viewModel: viewModel, mode: presentation.mode)
                .frame(width: 360, alignment: .leading)
                .transition(.blurReplace)
        case .orchestraCompact:
            HStack(spacing: 8) {
                IslandOrchestraCompactLeading(viewModel: viewModel)
                Text(viewModel.orchestra?.islandLine(agentName: viewModel.agentName) ?? "")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .fixedSize()
            }
            .padding(.horizontal, 4)
            .transition(.blurReplace)
        case .expanded, .hidden:
            RunDetailsView(viewModel: viewModel)
                .frame(width: 340, alignment: .leading)
                .transition(.blurReplace)
        }
    }
}

/// Compact layout used by the floating island (no notch): badge and round in one line.
struct IslandCompactPill: View {
    let viewModel: RunViewModel

    var body: some View {
        HStack(spacing: 8) {
            IslandCompactLeadingView(viewModel: viewModel)
            IslandCompactTrailingView(viewModel: viewModel)
        }
        .padding(.horizontal, 4)
    }
}
