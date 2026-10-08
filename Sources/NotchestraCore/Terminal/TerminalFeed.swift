import Foundation

/// Decides how the terminal view updates its text when the content changes, keeping at most `limit`
/// lines on screen. The full content stays in the transcript (and on disk); "Copiar tudo" copies it all.
///
/// Content is identified by a key (run, round and tab). Same key with more lines appends; a new key, or
/// fewer lines than before, replaces everything.
public struct TerminalFeed: Sendable, Equatable {
    public enum Change: Sendable, Equatable {
        case none
        /// Replace the whole text with the lines from `from` to the end.
        case reset(from: Int)
        /// Remove the first `removeFirst` lines on screen, then append the lines from `from` to the end.
        case append(from: Int, removeFirst: Int)
    }

    public let limit: Int
    public private(set) var key: String?
    /// Lines of the content (shown or not).
    public private(set) var total = 0
    /// Lines at the start of the content that are not on screen.
    public private(set) var hidden = 0

    public init(limit: Int = 5000) {
        self.limit = max(1, limit)
    }

    /// Lines on screen.
    public var shown: Int { total - hidden }

    public mutating func update(key: String, total: Int) -> Change {
        let newHidden = max(0, total - limit)
        if key != self.key || total < self.total {
            self.key = key
            self.total = total
            hidden = newHidden
            return .reset(from: newHidden)
        }
        guard total > self.total else { return .none }
        let from = self.total
        let removeFirst = newHidden - hidden
        self.total = total
        hidden = newHidden
        // Every line on screen goes away: start over.
        if from <= newHidden { return .reset(from: newHidden) }
        return .append(from: from, removeFirst: removeFirst)
    }

    /// Forgets the content: the next update resets.
    public mutating func clear() {
        key = nil
        total = 0
        hidden = 0
    }
}
