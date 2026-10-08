import SwiftUI

/// Frames of a few composer controls, for the debug interaction check (`--check-composer`), which
/// cannot read the SwiftUI accessibility tree without an assistive client. No-op in release builds.
@MainActor
enum CheckAnchors {
    /// Frames in the hosting view's coordinates (top-left origin), by id.
    static var frames: [String: CGRect] = [:]
}

extension View {
    func checkAnchor(_ id: String) -> some View {
        #if DEBUG
        onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { CheckAnchors.frames[id] = $0 }
        #else
        self
        #endif
    }
}
