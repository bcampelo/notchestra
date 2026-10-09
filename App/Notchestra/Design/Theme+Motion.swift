import NotchestraCore
import SwiftUI

/// The MASTER springs (`entrada`, `resposta`, `troca`, `cascata`) as SwiftUI animations. With
/// "Reduzir movimento" every one becomes a 150 ms fade (`Motion.curve(reduceMotion:)`).
extension Animation {
    static func theme(_ motion: Motion, reduceMotion: Bool) -> Animation? {
        Animation(motion.curve(reduceMotion: reduceMotion))
    }

    /// Item `index` of a list entering in `cascata`.
    static func cascade(index: Int, reduceMotion: Bool) -> Animation? {
        theme(.cascata, reduceMotion: reduceMotion)?.delay(Motion.cascadeDelay(index: index, reduceMotion: reduceMotion))
    }

    init?(_ curve: MotionCurve) {
        switch curve {
        case .spring(let response, let damping): self = .spring(response: response, dampingFraction: damping)
        case .easeOut(let duration): self = .easeOut(duration: duration)
        case .fade(let duration): self = .easeInOut(duration: duration)
        case .none: return nil
        }
    }
}

extension View {
    /// `.animation(_:value:)` with a MASTER motion, honoring "Reduzir movimento".
    func themeAnimation<V: Equatable>(_ motion: Motion, value: V) -> some View {
        modifier(ThemeAnimation(motion: motion, value: value))
    }
}

private struct ThemeAnimation<V: Equatable>: ViewModifier {
    let motion: Motion
    let value: V

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content.animation(.theme(motion, reduceMotion: reduceMotion), value: value)
    }
}

/// `withAnimation` with a MASTER motion. Callers read `accessibilityReduceMotion` from the environment.
@MainActor
func withThemeAnimation<Result>(_ motion: Motion, reduceMotion: Bool, _ body: () throws -> Result) rethrows -> Result {
    try withAnimation(.theme(motion, reduceMotion: reduceMotion), body)
}
