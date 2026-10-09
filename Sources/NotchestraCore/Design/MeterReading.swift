/// Level of a channel meter (MASTER, "Medidor de canal"): 0...1, lit as vertical segments or as a
/// horizontal bar. Rises in 80 ms and falls in 600 ms, like a VU.
public struct MeterReading: Sendable, Equatable {
    public static let rise = 0.08
    public static let fall = 0.6
    /// Part of a segment that lights it dimly.
    public static let partialThreshold = 0.25

    public enum Segment: Sendable, Equatable {
        case lit, partial, off
    }

    /// 0...1.
    public let level: Double

    public init(level: Double) {
        self.level = level.isFinite ? min(1, max(0, level)) : 0
    }

    /// Lines per second of an agent: each `LineRate.linesPerSegment` lights one of `segments`.
    public init(rate: Double, segments: Int = 5) {
        let full = LineRate.linesPerSegment * Double(max(1, segments))
        self.init(level: rate / full)
    }

    public static let silent = MeterReading(level: 0)

    /// State of segment `index` (0 at the bottom) of `count`.
    public func segment(_ index: Int, of count: Int) -> Segment {
        let value = level * Double(count) - Double(index)
        if value >= 1 - 1e-9 { return .lit }
        return value >= Self.partialThreshold ? .partial : .off
    }

    /// Animation from `old` to `new`: fast going up, slow coming down, still with "Reduzir movimento"
    /// (the MASTER keeps meters static then).
    public static func curve(from old: Double, to new: Double, reduceMotion: Bool) -> MotionCurve {
        if reduceMotion || old == new { return .none }
        return .easeOut(duration: new > old ? rise : fall)
    }
}
