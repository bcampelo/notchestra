import Foundation

/// The VU behavior of a channel meter (MASTER, "Medidor de canal"): the shown level chases the
/// target set by the agent's lines per second, rising in `MeterReading.rise` (80 ms) and falling in
/// `MeterReading.fall` (600 ms) with an ease out. A new target retargets from the level on screen,
/// so the meter never jumps and every movement can be interrupted. Once settled it stays still.
public struct MeterBallistics: Sendable, Equatable {
    /// Level when the current movement started.
    public private(set) var start: Double
    /// Level the meter is moving to.
    public private(set) var target: Double
    public private(set) var startedAt: Date
    /// Seconds of the current movement (0 when it jumped or is still).
    public private(set) var duration: Double

    public init(level: Double, at date: Date = Date()) {
        let level = MeterReading(level: level).level
        start = level
        target = level
        startedAt = date
        duration = 0
    }

    /// Level on screen at `now`, 0...1.
    public func level(at now: Date) -> Double {
        guard duration > 0, now < settlesAt else { return target }
        let progress = min(1, max(0, now.timeIntervalSince(startedAt) / duration))
        return start + (target - start) * Self.easeOut(progress)
    }

    /// When the current movement ends.
    public var settlesAt: Date { startedAt.addingTimeInterval(duration) }

    /// True once the meter has reached its target and needs no more frames.
    public func isSettled(at now: Date) -> Bool {
        duration == 0 || now >= settlesAt
    }

    /// Moves to `level` from wherever the meter is at `now`. With "Reduzir movimento" it jumps (the
    /// MASTER keeps meters static then).
    public mutating func retarget(to level: Double, at now: Date, reduceMotion: Bool) {
        let new = MeterReading(level: level).level
        let current = self.level(at: now)
        startedAt = now
        target = new
        switch MeterReading.curve(from: current, to: new, reduceMotion: reduceMotion) {
        case .easeOut(let seconds):
            start = current
            duration = seconds
        default:
            start = new
            duration = 0
        }
    }

    /// Cubic ease out: quick at first, gentle at the end, like the needle of a VU.
    static func easeOut(_ progress: Double) -> Double {
        let rest = 1 - progress
        return 1 - rest * rest * rest
    }
}
