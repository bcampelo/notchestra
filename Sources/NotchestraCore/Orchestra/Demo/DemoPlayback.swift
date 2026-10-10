import Foundation

/// Plays the beats of `DemoOrchestraScript` on a clock: which beats are due now, with pause (the
/// clock stops) and a jump forward ("Aprovar plano" skips the rest of the wait). The app asks
/// `due(at:)` a few times per second and applies what comes back.
public struct DemoPlayback: Sendable {
    public let beats: [DemoOrchestraScript.Beat]
    /// Index of the next beat to hand out.
    public private(set) var next = 0
    private let start: Date
    /// Seconds added by jumps and taken away by pauses.
    private var shift: TimeInterval = 0
    private var pausedAt: Date?

    public init(beats: [DemoOrchestraScript.Beat] = DemoOrchestraScript.beats(), start: Date = Date()) {
        self.beats = beats
        self.start = start
    }

    public var isPaused: Bool { pausedAt != nil }
    public var isDone: Bool { next >= beats.count }

    /// Seconds of the script played at `date` (stopped while paused).
    public func elapsed(at date: Date) -> TimeInterval {
        let now = pausedAt ?? date
        return max(0, now.timeIntervalSince(start) + shift)
    }

    /// The beats due at `date` that were not handed out yet, in order. Nothing while paused.
    public mutating func due(at date: Date) -> [DemoOrchestraScript.Beat] {
        guard pausedAt == nil else { return [] }
        let elapsed = elapsed(at: date)
        var due: [DemoOrchestraScript.Beat] = []
        while next < beats.count, beats[next].offset <= elapsed {
            due.append(beats[next])
            next += 1
        }
        return due
    }

    public mutating func pause(at date: Date) {
        guard pausedAt == nil else { return }
        pausedAt = date
    }

    public mutating func resume(at date: Date) {
        guard let pausedAt else { return }
        shift -= date.timeIntervalSince(pausedAt)
        self.pausedAt = nil
    }

    /// Moves the clock forward to `offset` (never back). The beats in between come with the next `due`.
    public mutating func skip(to offset: TimeInterval, at date: Date) {
        let elapsed = elapsed(at: date)
        guard offset > elapsed else { return }
        shift += offset - elapsed
    }
}
