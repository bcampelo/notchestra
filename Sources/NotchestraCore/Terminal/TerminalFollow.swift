import Foundation

/// Automatic scrolling of the terminal. It follows new lines while the view is at the bottom, pauses
/// when the user scrolls up, and resumes at the bottom or with "Ir para o fim".
public struct TerminalFollow: Sendable, Equatable {
    public private(set) var isFollowing = true
    /// Lines that arrived while paused, for the "Ir para o fim" button.
    public private(set) var unseen = 0

    /// Distance from the bottom, in points, that still counts as "at the bottom".
    public static let tolerance: Double = 24

    public init() {}

    /// The user scrolled (or the view resized).
    public mutating func scrolled(atBottom: Bool) {
        isFollowing = atBottom
        if atBottom { unseen = 0 }
    }

    /// New lines were appended. Returns whether the view should scroll to the end.
    @discardableResult
    public mutating func appended(_ count: Int) -> Bool {
        if !isFollowing { unseen += count }
        return isFollowing
    }

    /// "Ir para o fim", a new tab or a new run.
    public mutating func jumpToEnd() {
        isFollowing = true
        unseen = 0
    }

    /// Moved away from the bottom on purpose (a search result above).
    public mutating func pause() {
        isFollowing = false
    }

    /// - Parameters:
    ///   - visibleMaxY: bottom edge of the visible area, in document coordinates (top-down).
    ///   - contentHeight: height of the whole document.
    public static func isAtBottom(visibleMaxY: Double, contentHeight: Double) -> Bool {
        contentHeight - visibleMaxY <= tolerance
    }
}
