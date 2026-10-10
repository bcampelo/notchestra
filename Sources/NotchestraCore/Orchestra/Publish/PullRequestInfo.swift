import Foundation

/// The pull request opened for an orchestra, saved in its `orchestra.json`.
public struct PullRequestInfo: Codable, Sendable, Equatable {
    public var url: String
    public var number: Int?
    /// The integration branch that was pushed.
    public var branch: String
    public var base: String
    public var openedAt: Date
    /// It already existed (opened by hand or by an earlier click); the branch was pushed again.
    public var existed: Bool

    public init(url: String, number: Int? = nil, branch: String, base: String, openedAt: Date = Date(), existed: Bool = false) {
        self.url = url
        self.number = number ?? Self.number(in: url)
        self.branch = branch
        self.base = base
        self.openedAt = openedAt
        self.existed = existed
    }

    /// 42 in `https://github.com/o/r/pull/42`.
    static func number(in url: String) -> Int? {
        guard let range = url.range(of: "/pull/") else { return nil }
        return Int(url[range.upperBound...].prefix { $0.isNumber })
    }
}
