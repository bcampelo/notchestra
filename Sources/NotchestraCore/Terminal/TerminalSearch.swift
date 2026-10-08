import Foundation

/// Find in the terminal (⌘F): matches of the query in the text on screen, and which one is current.
/// Case and diacritic insensitive. Ranges are UTF-16 offsets, as used by the text view.
public struct TerminalSearch: Sendable, Equatable {
    public var query: String {
        didSet { if query != oldValue { current = nil } }
    }
    public private(set) var matches: [NSRange] = []
    public private(set) var current: Int?

    public init(query: String = "") {
        self.query = query
    }

    public var currentRange: NSRange? { current.map { matches[$0] } }

    /// "3 de 12", "Nenhum resultado", or empty without a query.
    public var status: String {
        guard !query.isEmpty else { return "" }
        guard let current, !matches.isEmpty else { return "Nenhum resultado" }
        return "\(current + 1) de \(matches.count)"
    }

    /// Searches `text` again after it changed (or the query did).
    /// - Parameter removedPrefix: UTF-16 length removed from the start of the text since the last update
    ///   (old lines trimmed), so the current match stays the same one.
    public mutating func update(text: String, removedPrefix: Int = 0) {
        let previous = currentRange.map { $0.location - removedPrefix }
        matches = Self.ranges(of: query, in: text)
        guard !matches.isEmpty else {
            current = nil
            return
        }
        if let previous {
            current = matches.firstIndex { $0.location >= previous } ?? matches.count - 1
        } else {
            current = 0
        }
    }

    public mutating func next() {
        guard !matches.isEmpty else { return }
        current = current.map { ($0 + 1) % matches.count } ?? 0
    }

    public mutating func previous() {
        guard !matches.isEmpty else { return }
        current = current.map { ($0 - 1 + matches.count) % matches.count } ?? matches.count - 1
    }

    public static func ranges(of query: String, in text: String) -> [NSRange] {
        guard !query.isEmpty else { return [] }
        let string = text as NSString
        var result: [NSRange] = []
        var searchRange = NSRange(location: 0, length: string.length)
        while searchRange.length > 0 {
            let found = string.range(of: query, options: [.caseInsensitive, .diacriticInsensitive], range: searchRange)
            guard found.location != NSNotFound, found.length > 0 else { break }
            result.append(found)
            let end = found.location + found.length
            searchRange = NSRange(location: end, length: string.length - end)
        }
        return result
    }
}
