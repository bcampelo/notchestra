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
    private let notchWatcher: NotchPointerWatcher

    init(viewModel: RunViewModel, usage: UsageModel? = nil) {
        self.viewModel = viewModel
        let presentation = presentation
        notch = DynamicNotch(hoverBehavior: [.keepVisible, .increaseShadow], style: .auto) {
            IslandExpandedView(viewModel: viewModel, presentation: presentation, usage: usage)
        } compactLeading: {
            IslandCompactLeadingView(viewModel: viewModel)
        } compactTrailing: {
            IslandCompactTrailingView(viewModel: viewModel)
        }
        // The island grows from the notch and goes straight between compact and expanded on hover,
        // with `entrada` (a 150 ms fade with "Reduzir movimento").
        let entrance = Animation.theme(.entrada, reduceMotion: Self.reduceMotion)
        notch.transitionConfiguration = DynamicNotchTransitionConfiguration(
            openingAnimation: entrance,
            conversionAnimation: entrance,
            skipIntermediateHides: true
        )
        notchWatcher = NotchPointerWatcher { [weak viewModel] inside in viewModel?.pointerAtNotch = inside }
        observeMode()
        observeHover()
        if usage != nil { notchWatcher.start() }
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

    /// "Reduzir movimento" of the system, read at each change (the island has no view to read it from).
    private static var reduceMotion: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    private func apply(_ mode: IslandMode) async {
        // The setting may have changed since launch.
        let entrance = Animation.theme(.entrada, reduceMotion: Self.reduceMotion)
        notch.transitionConfiguration.openingAnimation = entrance
        notch.transitionConfiguration.conversionAnimation = entrance
        let screen = NSScreen.screens.first ?? NSScreen.main
        let hasNotch = screen?.auxiliaryTopLeftArea != nil && screen?.auxiliaryTopRightArea != nil
        presentation.hasNotch = hasNotch
        if mode != .hidden {
            withThemeAnimation(.entrada, reduceMotion: Self.reduceMotion) { presentation.mode = mode }
        }
        guard let screen else { return }
        switch mode {
        case .hidden:
            await notch.hide()
        case .compact where hasNotch, .orchestraCompact where hasNotch:
            await notch.compact(on: screen)
        case .compact, .expanded, .result, .limits, .orchestraApproval, .orchestraCompact, .orchestraExpanded, .orchestraResult:
            // Without a notch the floating island shows the compact layout inside the expanded window.
            await notch.expand(on: screen)
        }
    }
}

/// Watches the pointer over the hardware notch, for the limits island when no run is on screen.
/// Mouse-moved monitors (global for other apps, local for this one) need no Accessibility permission.
/// The pointer must rest 0.25 s on the notch before it counts, so crossing the menu bar does not
/// open the island; leaving counts after 0.4 s, time for the island's own hover to take over.
@MainActor
final class NotchPointerWatcher {
    private let onChange: (Bool) -> Void
    private var monitors: [Any] = []
    private var inside = false
    private var reported = false
    private var pending: Task<Void, Never>?

    init(onChange: @escaping (Bool) -> Void) {
        self.onChange = onChange
    }

    func start() {
        guard monitors.isEmpty else { return }
        if let global = NSEvent.addGlobalMonitorForEvents(matching: .mouseMoved, handler: { [weak self] _ in
            MainActor.assumeIsolated { self?.check() }
        }) { monitors.append(global) }
        if let local = NSEvent.addLocalMonitorForEvents(matching: .mouseMoved, handler: { [weak self] event in
            MainActor.assumeIsolated { self?.check() }
            return event
        }) { monitors.append(local) }
    }

    func stop() {
        for monitor in monitors { NSEvent.removeMonitor(monitor) }
        monitors = []
    }

    private func check() {
        let now = Self.notchRects().contains { $0.contains(NSEvent.mouseLocation) }
        guard now != inside else { return }
        inside = now
        pending?.cancel()
        pending = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(now ? 250 : 400))
            guard !Task.isCancelled, let self, self.inside == now, self.reported != now else { return }
            self.reported = now
            self.onChange(now)
        }
    }

    /// The notch of each screen that has one, in global coordinates, a little taller to catch the top edge.
    static func notchRects() -> [CGRect] {
        NSScreen.screens.compactMap { screen in
            guard let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea else { return nil }
            let frame = screen.frame
            let height = max(screen.safeAreaInsets.top, left.height)
            let minX = frame.minX + left.width
            let maxX = frame.maxX - right.width
            guard maxX > minX else { return nil }
            return CGRect(x: minX, y: frame.maxY - height, width: maxX - minX, height: height + 1)
        }
    }
}
