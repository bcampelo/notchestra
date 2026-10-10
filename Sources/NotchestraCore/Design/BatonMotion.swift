import Foundation

/// The mascot's baton while it conducts: one beat per output of the agent, alternating up and down,
/// never on a fixed loop. With no output for `restAfter` the baton rests at its pose; with
/// "Reduzir movimento" it never moves.
public struct BatonMotion: Sendable, Equatable {
    /// Degrees of each beat away from the pose (alternating sign).
    public static let swing = 12.0
    /// Beats closer than this are merged, so a burst of lines does not make the baton shake.
    public static let minBeatInterval: TimeInterval = 0.18
    /// Quiet time after which the baton goes back to the pose.
    public static let restAfter: TimeInterval = 1.2

    /// Beats so far; the sign of the swing alternates with it.
    public private(set) var beat = 0
    public private(set) var lastBeatAt: Date?
    /// Lines seen by `update(lineCount:at:)`.
    public private(set) var lineCount = 0

    public init() {}

    /// Starts from a counter that already has lines, without a beat (a view that appears late).
    public init(lineCount: Int) {
        self.lineCount = max(0, lineCount)
    }

    /// One output line of the agent.
    public mutating func record(at date: Date) {
        lineCount += 1
        beatIfDue(at: date)
    }

    /// A counter of output lines that only grows (the stage of an orchestra). Beats once when it grew;
    /// a smaller counter (a new orchestra) starts over without a beat.
    public mutating func update(lineCount count: Int, at date: Date) {
        defer { lineCount = count }
        guard count > lineCount else { return }
        beatIfDue(at: date)
    }

    /// The baton is following the output at `now`.
    public func isMoving(at now: Date) -> Bool {
        guard let lastBeatAt else { return false }
        let quiet = now.timeIntervalSince(lastBeatAt)
        return quiet >= 0 && quiet < Self.restAfter
    }

    /// Degrees to add to the baton of `pose` at `now`: ±`swing` while the agent writes and the pose
    /// conducts, 0 otherwise.
    public func swing(pose: MascotPose, at now: Date, reduceMotion: Bool) -> Double {
        swing(follows: pose.followsOutput, at: now, reduceMotion: reduceMotion)
    }

    /// The same beat for anything that follows the output (a musician's instrument while it plays):
    /// ±`swing` while `follows` and the agent writes, 0 otherwise.
    public func swing(follows: Bool, at now: Date, reduceMotion: Bool) -> Double {
        guard follows, !reduceMotion, isMoving(at: now) else { return 0 }
        return beat.isMultiple(of: 2) ? Self.swing : -Self.swing
    }

    private mutating func beatIfDue(at date: Date) {
        if let lastBeatAt, date.timeIntervalSince(lastBeatAt) < Self.minBeatInterval, date >= lastBeatAt { return }
        beat &+= 1
        lastBeatAt = date
    }
}
