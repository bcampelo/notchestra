import Foundation

/// Limits how often the stage is redrawn: agents can print hundreds of lines per second, the UI is
/// updated at most `maxPerSecond` times. Changes in between are not lost: the caller schedules one
/// trailing update.
///
/// Usage: on each change call `request(at:)`. `.publishNow` means publish and call `published(at:)`;
/// `.publish(after:)` means schedule one publication after that delay (then call `published(at:)`);
/// `.alreadyScheduled` means one is on its way and will carry this change too.
public struct UpdateThrottle: Sendable, Equatable {
    public static let maxPerSecond = 10

    public enum Decision: Sendable, Equatable {
        case publishNow
        case publish(after: TimeInterval)
        case alreadyScheduled
    }

    public let interval: TimeInterval
    public private(set) var lastPublished: Date?
    public private(set) var isScheduled = false

    public init(interval: TimeInterval = 1 / Double(UpdateThrottle.maxPerSecond)) {
        self.interval = interval
    }

    public mutating func request(at now: Date) -> Decision {
        if isScheduled { return .alreadyScheduled }
        guard let lastPublished else { return .publishNow }
        let elapsed = now.timeIntervalSince(lastPublished)
        if elapsed >= interval { return .publishNow }
        isScheduled = true
        return .publish(after: interval - elapsed)
    }

    public mutating func published(at now: Date) {
        lastPublished = now
        isScheduled = false
    }
}
