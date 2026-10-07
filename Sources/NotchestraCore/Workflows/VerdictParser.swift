import Foundation

/// Extracts the last `<<<NOTCHESTRA_VERDICT ... NOTCHESTRA_VERDICT>>>` block from a reviewer answer.
public enum VerdictParser {
    public static let openMarker = "<<<NOTCHESTRA_VERDICT"
    public static let closeMarker = "NOTCHESTRA_VERDICT>>>"

    public enum ParseError: Error, Equatable, CustomStringConvertible {
        case noBlock
        case invalidJSON(String)

        public var description: String {
            switch self {
            case .noBlock: "No NOTCHESTRA_VERDICT block found."
            case .invalidJSON(let reason): "Verdict block is not valid JSON: \(reason)"
            }
        }
    }

    public static func parse(_ text: String) throws(ParseError) -> Verdict {
        guard let json = lastBlock(in: text) else { throw .noBlock }
        do {
            return try JSONDecoder().decode(Verdict.self, from: Data(json.utf8))
        } catch {
            throw .invalidJSON(String(describing: error))
        }
    }

    /// Body of the last complete block, or nil when there is none.
    static func lastBlock(in text: String) -> String? {
        // Search backwards for a close marker that has an open marker before it.
        var searchEnd = text.endIndex
        while let close = text.range(of: closeMarker, options: .backwards, range: text.startIndex..<searchEnd) {
            if let open = text.range(of: openMarker, options: .backwards, range: text.startIndex..<close.lowerBound) {
                return String(text[open.upperBound..<close.lowerBound])
                    .trimmingCharacters(in: .whitespacesAndNewlines)
            }
            searchEnd = close.lowerBound
        }
        return nil
    }
}
