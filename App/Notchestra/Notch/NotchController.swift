import AppKit
import DynamicNotchKit
import NotchestraCore
import Observation
import SwiftUI

/// What the island content should draw. Kept separately from `IslandMode` so the content stays
/// on screen while the island animates to hidden.
@MainActor
@Observable
final class IslandPresentation {
    var mode: IslandMode = .compact
    /// False on Macs without a notch, where DynamicNotchKit floats the island and has no compact state.
    var hasNotch = true
}

/// Drives the DynamicNotchKit window from `RunViewModel.islandMode`.
@MainActor
final class NotchController {
    private typealias Notch = DynamicNotch<IslandExpandedView, IslandCompactLeadingView, IslandCompactTrailingView>

    private let viewModel: RunViewModel
    private let presentation = IslandPresentation()
    private let notch: Notch
    private var applied: IslandMode = .hidden
    private var isApplying = false

    init(viewModel: RunViewModel) {
        self.viewModel = viewModel
        let presentation = presentation
        notch = DynamicNotch(hoverBehavior: [.keepVisible, .increaseShadow], style: .auto) {
            IslandExpandedView(viewModel: viewModel, presentation: presentation)
        } compactLeading: {
            IslandCompactLeadingView(viewModel: viewModel)
        } compactTrailing: {
            IslandCompactTrailingView(viewModel: viewModel)
        }
        // Go straight between compact and expanded on hover, with a spring.
        notch.transitionConfiguration = DynamicNotchTransitionConfiguration(
            conversionAnimation: .spring(duration: 0.35, bounce: 0.2),
            skipIntermediateHides: true
        )
        observeMode()
        observeHover()
    }

    private func observeMode() {
        withObservationTracking {
            _ = viewModel.islandMode
        } onChange: { [weak self] in
            Task { @MainActor in
                self?.sync()
                self?.observeMode()
            }
        }
    }

    private func observeHover() {
        let hovering = notch.$isHovering.values
        Task { [weak self] in
            for await value in hovering {
                self?.viewModel.isHovering = value
            }
        }
    }

    /// Applies the latest mode, one animation at a time.
    private func sync() {
        guard !isApplying else { return }
        isApplying = true
        Task {
            defer { isApplying = false }
            while viewModel.islandMode != applied {
                let target = viewModel.islandMode
                await apply(target)
                applied = target
            }
        }
    }

    private func apply(_ mode: IslandMode) async {
        let screen = NSScreen.screens.first ?? NSScreen.main
        let hasNotch = screen?.auxiliaryTopLeftArea != nil && screen?.auxiliaryTopRightArea != nil
        presentation.hasNotch = hasNotch
        if mode != .hidden {
            withAnimation(.spring(duration: 0.35, bounce: 0.2)) { presentation.mode = mode }
        }
        guard let screen else { return }
        switch mode {
        case .hidden:
            await notch.hide()
        case .compact where hasNotch:
            await notch.compact(on: screen)
        case .compact, .expanded, .result:
            // Without a notch the floating island shows the compact layout inside the expanded window.
            await notch.expand(on: screen)
        }
    }
}
