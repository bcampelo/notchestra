import Foundation
import Testing
@testable import NotchestraCore

@Suite struct TerminalFollowTests {
    @Test func followsUntilTheUserScrollsUp() {
        var follow = TerminalFollow()
        let scrolls = follow.appended(3)
        #expect(scrolls)
        #expect(follow.unseen == 0)
        follow.scrolled(atBottom: false)
        let first = follow.appended(2)
        let second = follow.appended(4)
        #expect(!first && !second)
        #expect(follow.unseen == 6)
    }

    @Test func resumesAtTheBottomOrOnJump() {
        var follow = TerminalFollow()
        follow.scrolled(atBottom: false)
        follow.appended(2)
        follow.scrolled(atBottom: true)
        #expect(follow.isFollowing)
        #expect(follow.unseen == 0)
        follow.pause()
        follow.appended(1)
        follow.jumpToEnd()
        #expect(follow.isFollowing)
        #expect(follow.unseen == 0)
    }

    @Test func bottomHasATolerance() {
        #expect(TerminalFollow.isAtBottom(visibleMaxY: 1000, contentHeight: 1000))
        #expect(TerminalFollow.isAtBottom(visibleMaxY: 980, contentHeight: 1000))
        #expect(!TerminalFollow.isAtBottom(visibleMaxY: 900, contentHeight: 1000))
        // Content shorter than the view.
        #expect(TerminalFollow.isAtBottom(visibleMaxY: 500, contentHeight: 200))
    }
}
