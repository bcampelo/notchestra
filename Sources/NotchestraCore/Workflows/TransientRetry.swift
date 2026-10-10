/// How often and after how long a call that hit a `TransientAgentError` is repeated.
public struct TransientRetry: Sendable, Equatable {
    /// Extra calls after the first one.
    public var maxRetries: Int
    public var delay: Duration

    public init(maxRetries: Int = 2, delay: Duration = .seconds(60)) {
        self.maxRetries = maxRetries
        self.delay = delay
    }

    /// Up to 2 more calls, 1 minute apart.
    public static let standard = TransientRetry()
    public static let never = TransientRetry(maxRetries: 0, delay: .zero)
}
