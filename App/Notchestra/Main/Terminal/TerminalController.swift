import AppKit
import NotchestraCore
import Observation

/// Drives the terminal `NSTextView`: appends only new lines (`TerminalFeed`), follows the end while the
/// user is at the bottom (`TerminalFollow`) and highlights search matches (`TerminalSearch`). The
/// decisions live in the core; this class applies them to AppKit.
@MainActor
@Observable
final class TerminalController {
    /// Tab picked by the user; nil follows the agent running now (`TerminalContent.defaultTab`).
    var selectedTab: TerminalTab?
    var isSearching = false
    private(set) var search = TerminalSearch()
    private(set) var follow = TerminalFollow()
    /// Lines of the content not on screen (above the limit).
    private(set) var hiddenLines = 0
    private(set) var totalLines = 0
    private(set) var didCopy = false
    /// Agent output follows the end; a prompt is a document read from the top.
    private(set) var followsOutput = true

    @ObservationIgnored private var feed = TerminalFeed()
    @ObservationIgnored private weak var textView: NSTextView?
    /// UTF-16 length of each line on screen (newline included), to trim the oldest ones.
    @ObservationIgnored private var lineLengths: [Int] = []
    @ObservationIgnored private var lastOrigin: CGPoint?
    /// Scrolling to a search match; bounds changes meanwhile are not the user's.
    @ObservationIgnored private var isRevealing = false
    @ObservationIgnored private var content: (key: String, total: Int, lines: (Int) -> [TerminalLine])?
    @ObservationIgnored private var copyReset: Task<Void, Never>?
    /// Channel color of the agent of the tab, for the symbol of its tool lines.
    @ObservationIgnored private var channel: NSColor?

    #if DEBUG
    /// Snapshots: start scrolled to the top, as if the user had scrolled up.
    @ObservationIgnored var debugStartAtTop = false
    #endif

    // MARK: Content

    /// New content for the view. `lines(from)` gives the lines from an offset to the end.
    func show(
        key: String, total: Int, followsOutput: Bool = true, channel: NSColor? = nil, lines: @escaping (Int) -> [TerminalLine]
    ) {
        if self.followsOutput != followsOutput { self.followsOutput = followsOutput }
        self.channel = channel
        content = (key, total, lines)
        sync()
    }

    func attach(_ textView: NSTextView) {
        self.textView = textView
        feed.clear()
        lineLengths = []
        lastOrigin = nil
        // Called from `makeNSView`: state changes wait for the end of the view update.
        Task { @MainActor in self.sync() }
    }

    private func sync() {
        guard let textView, let storage = textView.textStorage, let content else { return }
        let change = feed.update(key: content.key, total: content.total)
        totalLines = feed.total
        hiddenLines = feed.hidden
        switch change {
        case .none:
            return
        case .reset(let from):
            let lines = content.lines(from)
            lineLengths = []
            storage.setAttributedString(render(lines))
            follow.jumpToEnd()
            updateSearch(removedPrefix: 0)
            if isSearching, search.currentRange != nil {
                revealCurrentMatch()
            } else if followsOutput {
                scrollToEndNow()
            } else {
                textView.scroll(.zero)
            }
            #if DEBUG
            if debugStartAtTop {
                follow.pause()
                textView.scroll(.zero)
            }
            #endif
        case .append(let from, let removeFirst):
            var removed = 0
            if removeFirst > 0 {
                removed = lineLengths.prefix(removeFirst).reduce(0, +)
                lineLengths.removeFirst(min(removeFirst, lineLengths.count))
                storage.deleteCharacters(in: NSRange(location: 0, length: min(removed, storage.length)))
            }
            let lines = content.lines(from)
            storage.append(render(lines))
            updateSearch(removedPrefix: removed)
            if follow.appended(lines.count), followsOutput { scrollToEndNow() }
        }
    }

    // MARK: Scrolling

    /// Clip view bounds changed. Only a change of origin is a scroll; a resize keeps following.
    func boundsChanged() {
        guard !isRevealing, let textView, let scrollView = textView.enclosingScrollView else { return }
        let visible = scrollView.contentView.bounds
        defer { lastOrigin = visible.origin }
        guard let lastOrigin, lastOrigin != visible.origin else {
            if follow.isFollowing, followsOutput { scrollToEndNow() }
            return
        }
        let atBottom = TerminalFollow.isAtBottom(visibleMaxY: visible.maxY, contentHeight: textView.frame.height)
        if atBottom != follow.isFollowing || (atBottom && follow.unseen > 0) { follow.scrolled(atBottom: atBottom) }
    }

    /// The text grew or was laid out again (the first layout happens after the text is set).
    func documentResized() {
        if follow.isFollowing, followsOutput { scrollToEndNow() }
    }

    /// "Ir para o fim".
    func jumpToEnd() {
        follow.jumpToEnd()
        scrollToEndNow()
    }

    private func scrollToEndNow() {
        guard let textView else { return }
        textView.layoutManager?.ensureLayout(for: textView.textContainer!)
        textView.scrollToEndOfDocument(nil)
    }

    // MARK: Search

    func openSearch() {
        isSearching = true
    }

    func closeSearch() {
        isSearching = false
        setQuery("")
    }

    func setQuery(_ query: String) {
        guard query != search.query else { return }
        search.query = query
        updateSearch(removedPrefix: 0)
        revealCurrentMatch()
    }

    func nextMatch() {
        search.next()
        highlight()
        revealCurrentMatch()
    }

    func previousMatch() {
        search.previous()
        highlight()
        revealCurrentMatch()
    }

    private func updateSearch(removedPrefix: Int) {
        guard let textView else { return }
        if search.query.isEmpty {
            if !search.matches.isEmpty { search.update(text: "") }
        } else {
            search.update(text: textView.string, removedPrefix: removedPrefix)
        }
        highlight()
    }

    private func highlight() {
        guard let textView, let layout = textView.layoutManager else { return }
        let all = NSRange(location: 0, length: (textView.string as NSString).length)
        layout.removeTemporaryAttribute(.backgroundColor, forCharacterRange: all)
        layout.removeTemporaryAttribute(.foregroundColor, forCharacterRange: all)
        // Past a few thousand matches the highlight says nothing more and costs layout time.
        for range in search.matches.prefix(2000) {
            layout.addTemporaryAttribute(.backgroundColor, value: TerminalStyle.match, forCharacterRange: range)
        }
        if let current = search.currentRange {
            layout.addTemporaryAttributes(
                [.backgroundColor: TerminalStyle.currentMatch, .foregroundColor: TerminalStyle.onMatch],
                forCharacterRange: current
            )
        }
    }

    /// Scrolls to the current match and pauses auto-scroll, so new lines or a relayout do not take the
    /// view back to the end. The scroll is ours, not the user's: it does not resume following.
    private func revealCurrentMatch() {
        guard let textView, let range = search.currentRange else { return }
        follow.pause()
        textView.layoutManager?.ensureLayout(for: textView.textContainer!)
        isRevealing = true
        textView.scrollRangeToVisible(range)
        isRevealing = false
        lastOrigin = textView.enclosingScrollView?.contentView.bounds.origin
        if textView.window?.isVisible == true { textView.showFindIndicator(for: range) }
    }

    // MARK: Copy

    func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        didCopy = true
        copyReset?.cancel()
        copyReset = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.5))
            guard !Task.isCancelled else { return }
            self?.didCopy = false
        }
    }

    // MARK: Rendering

    private func render(_ lines: [TerminalLine]) -> NSAttributedString {
        let result = NSMutableAttributedString()
        for line in lines {
            let text = line.text + "\n"
            lineLengths.append((text as NSString).length)
            let attributed = NSMutableAttributedString(string: text, attributes: TerminalStyle.attributes(for: line.kind))
            // "✎ Edit a.swift", "$ swift test": the symbol and its space take the symbol color.
            if let color = TerminalStyle.symbolColor(for: line.kind, channel: channel),
               let space = line.text.firstIndex(of: " ") {
                let length = (String(line.text[..<space]) as NSString).length
                attributed.addAttribute(.foregroundColor, value: color, range: NSRange(location: 0, length: length))
            }
            result.append(attributed)
        }
        return result
    }
}
