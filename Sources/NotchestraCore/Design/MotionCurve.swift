/// How a value changes on screen. Plain data, so the core does not import SwiftUI.
public enum MotionCurve: Sendable, Equatable {
    case spring(response: Double, damping: Double)
    case easeOut(duration: Double)
    case fade(duration: Double)
    /// Jumps to the new value.
    case none
}
