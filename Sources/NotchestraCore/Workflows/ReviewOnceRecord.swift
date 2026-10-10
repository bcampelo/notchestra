import Foundation

/// `review.json` of a review-once run (`~/Library/Application Support/Notchestra/reviews/<id>/`).
public struct ReviewOnceRecord: Codable, Sendable, Equatable {
    public let reviewId: String
    /// With the folder resolved and the base commit as a full hash.
    public let config: ReviewOnceConfig
    public let startedAt: Date
    /// HEAD when the review started.
    public let headCommit: String
    public var finishedAt: Date?
    public var outcome: RunOutcome?
    public var detail: String?
    public var verdict: Verdict?
    /// Calls of the reviewer with the tokens and dollars they used (`AgentCall`).
    public var calls: [AgentCall]?

    public init(reviewId: String, config: ReviewOnceConfig, startedAt: Date, headCommit: String) {
        self.reviewId = reviewId
        self.config = config
        self.startedAt = startedAt
        self.headCommit = headCommit
    }
}
