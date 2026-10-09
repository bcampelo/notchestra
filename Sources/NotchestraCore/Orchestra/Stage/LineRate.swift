import Foundation

/// Lines per second of an agent, over the last `window` seconds. Drives the channel meter of a tile.
public struct LineRate: Sendable, Equatable {
    /// Seconds counted.
    public static let window: TimeInterval = 2
    /// Lines per second that light one segment of the meter.
    public static let linesPerSegment = 3.0
    /// Times kept at most (a burst of thousands of lines does not grow the buffer).
    static let limit = 512

    private var times: [Date] = []

    public init() {}

    public mutating func record(at date: Date) {
        times.append(date)
        prune(before: date.addingTimeInterval(-Self.window))
        if times.count > Self.limit { times.removeFirst(times.count - Self.limit) }
    }

    /// Lines per second at `now` (0 once the agent has been quiet for a whole window).
    public func rate(at now: Date) -> Double {
        let start = now.addingTimeInterval(-Self.window)
        let count = times.reversed().prefix { $0 > start }.filter { $0 <= now }.count
        return Double(count) / Self.window
    }

    /// Whole number shown next to the meter ("11 linhas/s").
    public func displayRate(at now: Date) -> Int {
        Int(rate(at: now).rounded())
    }

    private mutating func prune(before start: Date) {
        if let index = times.firstIndex(where: { $0 > start }), index > 0 {
            times.removeFirst(index)
        } else if times.last.map({ $0 <= start }) == true {
            times.removeAll()
        }
    }

    /// Segments of the channel meter for a rate: whole segments lit, and a dim one for the rest
    /// when it is at least a quarter of a segment.
    public struct Meter: Sendable, Equatable {
        public let lit: Int
        public let partial: Bool
        public let segments: Int

        public init(lit: Int, partial: Bool, segments: Int) {
            self.lit = lit
            self.partial = partial
            self.segments = segments
        }
    }

    public static func meter(rate: Double, segments: Int = 5) -> Meter {
        guard rate > 0, segments > 0 else { return Meter(lit: 0, partial: false, segments: segments) }
        let value = rate / linesPerSegment
        let lit = min(segments, Int(value))
        let partial = lit < segments && value - Double(lit) >= 0.25
        return Meter(lit: lit, partial: partial, segments: segments)
    }
}
