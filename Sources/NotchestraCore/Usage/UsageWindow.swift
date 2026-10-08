import Foundation

/// One quota window of an agent: how much of it was used and when it starts over.
public struct UsageWindow: Codable, Sendable, Equatable, Identifiable {
    /// Length of the window, so the UI can name it ("5h", "7 dias").
    public enum Span: String, Codable, Sendable, Equatable {
        case fiveHours, day, week, month, unknown

        /// From a length in minutes (Codex `window_minutes`). Close values count, monthly windows vary.
        public static func minutes(_ minutes: Int) -> Span {
            switch minutes {
            case 280...320: .fiveHours
            case 1380...1500: .day
            case 9_800...10_400: .week
            case 40_000...45_000: .month
            default: .unknown
            }
        }
    }

    /// Stable id from the source ("five_hour", "gemini-weekly").
    public let id: String
    public let span: Span
    /// Name given by the vendor when there are several windows of the same span ("Gemini Models").
    public let name: String?
    /// 0 to 100, may pass 100.
    public let usedPercent: Double
    public let resetsAt: Date?

    public init(id: String, span: Span, name: String? = nil, usedPercent: Double, resetsAt: Date?) {
        self.id = id
        self.span = span
        self.name = name
        self.usedPercent = usedPercent
        self.resetsAt = resetsAt
    }

    /// The reset time already passed, so the reading no longer applies (the window started over).
    public func hasReset(now: Date) -> Bool {
        guard let resetsAt else { return false }
        return resetsAt <= now
    }

    /// Used percent now: 0 once the window has reset, otherwise the reading, clamped to 0...100.
    public func currentPercent(now: Date) -> Double {
        hasReset(now: now) ? 0 : min(max(usedPercent, 0), 100)
    }
}
