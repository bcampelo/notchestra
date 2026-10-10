import NotchestraCore
import SwiftUI

/// Content of the expanded island: run details on hover, the result at the end, the limits with no
/// run, or the compact layout on Macs without a notch. The six states of `Notch.dc.html`. Each state
/// grows from the notch (`entrada`, top anchor) as it replaces the previous one.
struct IslandExpandedView: View {
    let viewModel: RunViewModel
    let presentation: IslandPresentation
    var usage: UsageModel?

    var body: some View {
        content
            .islandOutline(outline, hasNotch: presentation.hasNotch)
            .padding(.top, presentation.hasNotch ? 4 : 0)
            .checkAnchor("island")
            // The notch is drawn black to blend with the hardware; keep text legible in light mode too.
            .environment(\.colorScheme, presentation.hasNotch ? .dark : colorScheme)
    }

    @Environment(\.colorScheme) private var colorScheme

    /// Amber while asking, green approved, red without approval (and while it stays on screen).
    private var outline: Color? {
        switch presentation.mode {
        case .orchestraApproval: Theme.accent
        case .result:
            switch viewModel.state.tone {
            case .success: Theme.success
            case .failure: Theme.danger
            default: nil
            }
        case .orchestraResult:
            switch viewModel.orchestra?.outcome {
            case .approved, .completed: Theme.success
            case .failed, .notApproved: Theme.danger
            default: nil
            }
        default: nil
        }
    }

    @ViewBuilder
    private var content: some View {
        switch presentation.mode {
        case .result:
            RunResultView(viewModel: viewModel)
                .frame(width: 440, alignment: .leading)
                .entranceTransition(from: .top)
        case .compact:
            IslandCompactPill(viewModel: viewModel, mode: .compact)
                .entranceTransition(from: .top)
        case .limits:
            if let usage {
                IslandLimitsView(usage: usage)
                    .frame(width: 400, alignment: .leading)
                    .entranceTransition(from: .top)
            }
        case .orchestraApproval, .orchestraExpanded, .orchestraResult:
            IslandOrchestraView(viewModel: viewModel, mode: presentation.mode)
                .frame(width: presentation.mode == .orchestraApproval ? 480 : 460, alignment: .leading)
                .entranceTransition(from: .top)
        case .orchestraCompact:
            HStack(spacing: 10) {
                IslandCompactLeadingView(viewModel: viewModel, mode: .orchestraCompact)
                Text(viewModel.orchestra?.islandLine(agentName: viewModel.agentName) ?? "")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
                    .fixedSize()
                IslandCompactTrailingView(viewModel: viewModel, mode: .orchestraCompact)
            }
            .padding(.horizontal, 4)
            .entranceTransition(from: .top)
        case .expanded, .hidden:
            RunDetailsView(viewModel: viewModel)
                .frame(width: 476, alignment: .leading)
                .entranceTransition(from: .top)
        }
    }
}

/// Compact layout used by the floating island (no notch): mascot, LED, meter and round in one line.
struct IslandCompactPill: View {
    let viewModel: RunViewModel
    var mode: IslandMode = .compact

    var body: some View {
        HStack(spacing: 10) {
            IslandCompactLeadingView(viewModel: viewModel, mode: mode)
            IslandCompactTrailingView(viewModel: viewModel, mode: mode)
        }
        .padding(.horizontal, 4)
    }
}
