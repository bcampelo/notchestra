import Foundation
import Testing
@testable import NotchestraCore

@Suite struct TerminalFeedTests {
    /// Applies the updates in order and returns their changes.
    private func changes(_ feed: inout TerminalFeed, _ updates: [(String, Int)]) -> [TerminalFeed.Change] {
        updates.map { feed.update(key: $0.0, total: $0.1) }
    }

    @Test func newKeyResets() {
        var feed = TerminalFeed(limit: 10)
        #expect(changes(&feed, [("a", 3), ("b", 2)]) == [.reset(from: 0), .reset(from: 0)])
        #expect(feed.shown == 2)
    }

    @Test func moreLinesAppendOnlyTheNewOnes() {
        var feed = TerminalFeed(limit: 10)
        #expect(changes(&feed, [("a", 3), ("a", 3), ("a", 5)]) == [
            .reset(from: 0), .none, .append(from: 3, removeFirst: 0),
        ])
        #expect(feed.shown == 5)
    }

    @Test func fewerLinesReset() {
        var feed = TerminalFeed(limit: 10)
        #expect(changes(&feed, [("a", 5), ("a", 2)]) == [.reset(from: 0), .reset(from: 0)])
    }

    @Test func keepsAtMostLimitLines() {
        var feed = TerminalFeed(limit: 10)
        #expect(changes(&feed, [("a", 25)]) == [.reset(from: 15)])
        #expect(feed.hidden == 15)
        #expect(changes(&feed, [("a", 28)]) == [.append(from: 25, removeFirst: 3)])
        #expect(feed.hidden == 18)
        #expect(feed.shown == 10)
    }

    @Test func appendBiggerThanLimitResets() {
        var feed = TerminalFeed(limit: 10)
        #expect(changes(&feed, [("a", 4), ("a", 30)]) == [.reset(from: 0), .reset(from: 20)])
        #expect(feed.shown == 10)
    }

    @Test func clearForcesReset() {
        var feed = TerminalFeed(limit: 10)
        _ = feed.update(key: "a", total: 4)
        feed.clear()
        #expect(changes(&feed, [("a", 4)]) == [.reset(from: 0)])
    }
}
