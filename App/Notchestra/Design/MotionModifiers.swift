import NotchestraCore
import SwiftUI

// The MASTER motions applied to views (docs/design/MASTER.md, "Teses" and "Movimento"). The numbers
// and rules live in `NotchestraCore.Motion`, `SlideDirection` and `MeterBallistics`, with tests.
// Every motion here is a SwiftUI spring or ease driven by a state change, so a new change retargets
// it from where it is (interruptible), nothing repeats on its own, and with "Reduzir movimento" each
// one becomes the 150 ms fade of `Motion.curve(reduceMotion:)`.

// MARK: Hover

extension View {
    /// Hover of a card (MASTER): scale 1.02 and a lit border, in and out with `resposta`. With
    /// "Reduzir movimento" only the border lights, with a fade.
    /// - Parameters:
    ///   - color: color of the lit border; the accent by default, the channel on a stage tile.
    ///   - isEnabled: off for a card that is already selected or cannot be opened.
    func hoverLift(radius: CGFloat = Theme.Radius.card, color: Color = Theme.accent, isEnabled: Bool = true) -> some View {
        modifier(HoverLift(radius: radius, color: color, isEnabled: isEnabled))
    }
}

private struct HoverLift: ViewModifier {
    let radius: CGFloat
    let color: Color
    let isEnabled: Bool

    @State private var isHovered = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var isLit: Bool { isHovered && isEnabled }

    func body(content: Content) -> some View {
        content
            .overlay {
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(color.opacity(isLit ? 0.45 : 0), lineWidth: 1)
                    .allowsHitTesting(false)
            }
            .scaleEffect(Motion.hoverScale(isHovered: isLit, reduceMotion: reduceMotion))
            .animation(.theme(.resposta, reduceMotion: reduceMotion), value: isLit)
            .onHover { isHovered = $0 }
    }
}

// MARK: Press and selection

extension View {
    /// Press of a button: sinks to `Motion.pressScale` with `resposta` (still with "Reduzir movimento").
    func pressMotion(_ isPressed: Bool) -> some View {
        modifier(PressMotion(isPressed: isPressed))
    }
}

private struct PressMotion: ViewModifier {
    let isPressed: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .scaleEffect(Motion.pressScale(isPressed: isPressed, reduceMotion: reduceMotion))
            .animation(.theme(.resposta, reduceMotion: reduceMotion), value: isPressed)
    }
}

// MARK: Cascade

extension EnvironmentValues {
    /// When the enclosing list appeared (or changed what it lists). Items that appear within
    /// `Motion.cascadeWindow` of it enter in `cascata`; later ones enter at once.
    var cascadeOrigin: Date? {
        get { self[CascadeOriginKey.self] }
        set { self[CascadeOriginKey.self] = newValue }
    }
}

private struct CascadeOriginKey: EnvironmentKey {
    static let defaultValue: Date? = nil
}

extension EnvironmentValues {
    /// Draws every motion at its end state. Set by the snapshots (`WindowSnapshots.capture`): the
    /// offscreen window does not run the delayed animations, so a cascade would stay half shown.
    var rendersMotionStill: Bool {
        get { self[RendersMotionStillKey.self] }
        set { self[RendersMotionStillKey.self] = newValue }
    }
}

private struct RendersMotionStillKey: EnvironmentKey {
    static let defaultValue = false
}

extension View {
    /// Marks a list whose items enter in `cascata`. A new `id` (another section, another round)
    /// starts a new cascade for the items it brings.
    func cascadeList<ID: Equatable>(id: ID) -> some View {
        modifier(CascadeList(id: id))
    }

    /// Item `index` of a `cascadeList`: rises `Motion.cascadeRise` pt and fades in with `entrada`,
    /// 30 ms after the previous item. Outside a `cascadeList` it shows at once.
    func cascadeItem(_ index: Int) -> some View {
        modifier(CascadeItem(index: index))
    }
}

private struct CascadeList<ID: Equatable>: ViewModifier {
    let id: ID
    @State private var origin = Date()

    func body(content: Content) -> some View {
        content
            .environment(\.cascadeOrigin, origin)
            .onChange(of: id) { origin = Date() }
    }
}

private struct CascadeItem: ViewModifier {
    let index: Int

    @Environment(\.cascadeOrigin) private var cascadeOrigin
    @Environment(\.rendersMotionStill) private var rendersStill
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isShown = false

    /// Nil outside a `cascadeList` or in a snapshot: the item shows at once.
    private var origin: Date? { rendersStill ? nil : cascadeOrigin }

    func body(content: Content) -> some View {
        content
            .opacity(isShown || origin == nil ? 1 : 0)
            .offset(y: isShown || origin == nil || reduceMotion ? 0 : Motion.cascadeRise)
            .onAppear {
                guard !isShown else { return }
                let elapsed = origin.map { Date().timeIntervalSince($0) } ?? .infinity
                guard let delay = Motion.cascadeDelay(index: index, elapsed: elapsed, reduceMotion: reduceMotion) else {
                    isShown = true
                    return
                }
                withAnimation(Animation.theme(.cascata, reduceMotion: reduceMotion)?.delay(delay)) { isShown = true }
            }
    }
}

// MARK: Transitions

extension View {
    /// `AnyTransition.themeEntrance`, reading "Reduzir movimento" from the environment. The parent
    /// animates the insertion with `themeAnimation(.entrada, value:)`.
    func entranceTransition(from anchor: UnitPoint) -> some View {
        modifier(EntranceTransition(anchor: anchor))
    }
}

private struct EntranceTransition: ViewModifier {
    let anchor: UnitPoint
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content.transition(.themeEntrance(from: anchor, reduceMotion: reduceMotion))
    }
}

extension AnyTransition {
    /// A panel or sheet growing from where it was called (`anchor`) with `entrada`; the island grows
    /// from the notch with `.top`. A fade with "Reduzir movimento".
    static func themeEntrance(from anchor: UnitPoint, reduceMotion: Bool) -> AnyTransition {
        reduceMotion ? .opacity : .scale(scale: Motion.entranceScale, anchor: anchor).combined(with: .opacity)
    }

    /// The next run of a `troca`: slides in from the side the user navigated to and the previous one
    /// fades out. Vertical in the run list, horizontal from the stage into a task run.
    static func themeSwap(_ swap: MainWindowModel.RunSwap, reduceMotion: Bool) -> AnyTransition {
        let distance = swap.direction.entryOffset(reduceMotion: reduceMotion)
        let offset = swap.isHorizontal ? CGSize(width: distance, height: 0) : CGSize(width: 0, height: distance)
        return .asymmetric(insertion: .offset(offset).combined(with: .opacity), removal: .opacity)
    }
}


// MARK: Meter

/// Level of a channel meter on screen, moving like a VU (`MeterBallistics`): it chases the reading,
/// up in 80 ms and down in 600 ms, and asks for frames only while it moves. Static with "Reduzir
/// movimento".
struct VUMeterLevel<Content: View>: View {
    let reading: MeterReading
    @ViewBuilder var content: (MeterReading) -> Content

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var ballistics: MeterBallistics
    @State private var isMoving = false

    init(reading: MeterReading, @ViewBuilder content: @escaping (MeterReading) -> Content) {
        self.reading = reading
        self.content = content
        _ballistics = State(initialValue: MeterBallistics(level: reading.level))
    }

    var body: some View {
        let ballistics = ballistics
        TimelineView(.animation(minimumInterval: 1.0 / 60, paused: !isMoving)) { context in
            content(MeterReading(level: ballistics.level(at: context.date)))
        }
        .onChange(of: reading.level) { _, level in
            var next = ballistics
            next.retarget(to: level, at: Date(), reduceMotion: reduceMotion)
            self.ballistics = next
        }
        // Frames only until the meter settles: a quiet agent leaves a still meter, not a running clock.
        .task(id: ballistics) {
            let end = ballistics.settlesAt
            guard end > Date() else {
                isMoving = false
                return
            }
            isMoving = true
            try? await Task.sleep(for: .seconds(end.timeIntervalSinceNow + 0.02))
            if !Task.isCancelled { isMoving = false }
        }
    }
}
