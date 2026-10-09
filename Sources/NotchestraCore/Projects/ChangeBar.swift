/// The small bar next to a file in "Arquivos alterados" (`Janela.dc.html`): a few 5×8 pt blocks,
/// green for added lines and red for removed ones, proportional to the change, on the track.
public enum ChangeBar {
    public enum Block: Sendable, Equatable {
        case added
        case removed
        case empty
    }

    /// `blocks` blocks for a file. Any change lights at least one block on its side; a file without
    /// changes (or binary) is all track.
    public static func blocks(additions: Int, deletions: Int, blocks: Int = 4) -> [Block] {
        let additions = max(0, additions), deletions = max(0, deletions)
        let total = additions + deletions
        guard total > 0, blocks > 0 else { return Array(repeating: .empty, count: max(0, blocks)) }
        // Small changes do not fill the bar: one block per 5 lines, up to all of them.
        var lit = min(blocks, max(1, Int((Double(total) / 5).rounded(.up))))
        // Both sides get a block when both changed.
        if additions > 0 && deletions > 0 { lit = max(lit, min(2, blocks)) }
        var added = Int((Double(lit) * Double(additions) / Double(total)).rounded())
        if additions > 0 { added = max(1, added) }
        if deletions > 0 { added = min(added, lit - 1) }
        let removed = deletions > 0 ? max(1, lit - added) : 0
        return Array(repeating: .added, count: added) + Array(repeating: .removed, count: removed)
            + Array(repeating: .empty, count: blocks - added - removed)
    }
}
