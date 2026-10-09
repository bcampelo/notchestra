/// The four motions of docs/design/MASTER.md ("Movimento"). The app turns a `MotionCurve` into a
/// SwiftUI animation; the numbers live here so they are tested and shared.
public enum Motion: String, Sendable, CaseIterable {
    /// Panels, sheets, the island growing from the notch. Spring 0.35 · 0.80.
    case entrada
    /// Hover, press, selection. Spring 0.25 · 1.00.
    case resposta
    /// Switching runs (slides in the direction of the navigation). Spring 0.30 · 0.90.
    case troca
    /// Lists, rounds, criteria: each item enters with `entrada`, 30 ms after the previous one.
    case cascata

    /// Delay between two items of a `cascata`.
    public static let cascadeStep = 0.03
    /// With "Reduzir movimento" every motion becomes a fade of this duration.
    public static let reducedFade = 0.15

    /// Spring response (seconds) and damping fraction.
    public var spring: (response: Double, damping: Double) {
        switch self {
        case .entrada, .cascata: (0.35, 0.80)
        case .resposta: (0.25, 1.00)
        case .troca: (0.30, 0.90)
        }
    }

    public func curve(reduceMotion: Bool) -> MotionCurve {
        if reduceMotion { return .fade(duration: Self.reducedFade) }
        let spring = spring
        return .spring(response: spring.response, damping: spring.damping)
    }

    /// Delay of item `index` (0 based) in a `cascata`. No delay with "Reduzir movimento".
    public static func cascadeDelay(index: Int, reduceMotion: Bool) -> Double {
        reduceMotion ? 0 : Double(max(0, index)) * cascadeStep
    }
}
