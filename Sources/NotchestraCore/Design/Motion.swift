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
        reduceMotion ? 0 : Double(min(max(0, index), cascadeLimit)) * cascadeStep
    }

    /// Items after this one enter together with it, so a long list is whole in under 0.4 s (the
    /// MASTER forbids an animation that holds an action back).
    public static let cascadeLimit = 12
    /// Seconds after a list appears in which its items still cascade. An item that shows up later
    /// (scrolled into view, a new run at the top) enters at once, without the delay.
    public static let cascadeWindow = 0.5

    /// Delay of item `index` that appears `elapsed` seconds after its list. Nil: the list has been on
    /// screen for a while, so the item enters with no delay.
    public static func cascadeDelay(index: Int, elapsed: Double, reduceMotion: Bool) -> Double? {
        guard elapsed < cascadeWindow else { return nil }
        return cascadeDelay(index: index, reduceMotion: reduceMotion)
    }

    /// Scale of a card under the pointer. None with "Reduzir movimento" (the lit border stays).
    public static let hoverScale = 1.02
    /// Scale of a button while pressed.
    public static let pressScale = 0.97

    public static func hoverScale(isHovered: Bool, reduceMotion: Bool) -> Double {
        isHovered && !reduceMotion ? hoverScale : 1
    }

    public static func pressScale(isPressed: Bool, reduceMotion: Bool) -> Double {
        isPressed && !reduceMotion ? pressScale : 1
    }

    /// How far a panel or sheet grows from: it starts at this scale at the point it was called from.
    public static let entranceScale = 0.94
    /// How far (points) the next run slides in during a `troca`.
    public static let swapDistance = 28.0
    /// Points an item of a `cascata` rises while it enters.
    public static let cascadeRise = 6.0
}
