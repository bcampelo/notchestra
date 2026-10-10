import Foundation

/// Extracts the last `<<<NOTCHESTRA_SCORE ... NOTCHESTRA_SCORE>>>` block from the maestro's answer.
public enum ScoreParser {
    public static let openMarker = "<<<NOTCHESTRA_SCORE"
    public static let closeMarker = "NOTCHESTRA_SCORE>>>"

    public enum ParseError: Error, Equatable, CustomStringConvertible {
        case noBlock
        case invalidJSON(String)
        /// Parsed, but the plan cannot run (duplicated ids, cycle...).
        case invalidScore([ScoreProblem])

        public var description: String {
            switch self {
            case .noBlock: "No NOTCHESTRA_SCORE block found."
            case .invalidJSON(let reason): "Score block is not valid JSON: \(reason)"
            case .invalidScore(let problems):
                "Score is not valid: " + problems.map(\.description).joined(separator: " ")
            }
        }
    }

    private struct Body: Decodable {
        let summary: String?
        let tasks: [ScoreTask]
    }

    /// Parses and validates. `request` is the user's request, kept in the score.
    public static func parse(_ text: String, request: String) throws(ParseError) -> Score {
        guard let json = lastBlock(in: text) else { throw .noBlock }
        return try decode(json, request: request)
    }

    /// A score file written by the maestro in a conversation: the bare JSON, a ```json fence around it,
    /// or the same block as the headless answer. An empty `request` takes the plan's summary.
    public static func parseFile(_ text: String, request: String) throws(ParseError) -> Score {
        if let json = lastBlock(in: text) { return try decode(json, request: request) }
        var json = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if json.hasPrefix("```") {
            json = json.split(separator: "\n", omittingEmptySubsequences: false).dropFirst()
                .joined(separator: "\n")
            if json.hasSuffix("```") { json = String(json.dropLast(3)) }
            json = json.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        guard json.hasPrefix("{") else { throw .noBlock }
        return try decode(json, request: request)
    }

    private static func decode(_ json: String, request: String) throws(ParseError) -> Score {
        let body: Body
        do {
            body = try JSONDecoder().decode(Body.self, from: Data(json.utf8))
        } catch {
            throw .invalidJSON(describe(error))
        }
        let summary = body.summary ?? ""
        let score = Score(request: request.isEmpty ? summary : request, summary: summary, tasks: body.tasks)
        let problems = score.problems
        guard problems.isEmpty else { throw .invalidScore(problems) }
        return score
    }

    static func lastBlock(in text: String) -> String? {
        var searchEnd = text.endIndex
        while let close = text.range(of: closeMarker, options: .backwards, range: text.startIndex..<searchEnd) {
            if let open = text.range(of: openMarker, options: .backwards, range: text.startIndex..<close.lowerBound) {
                return String(text[open.upperBound..<close.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
            }
            searchEnd = close.lowerBound
        }
        return nil
    }

    /// Short, model-readable reason ("missing key 'title' in tasks[1]").
    private static func describe(_ error: any Error) -> String {
        func path(_ context: DecodingError.Context) -> String {
            context.codingPath.map { $0.intValue.map { "[\($0)]" } ?? ".\($0.stringValue)" }.joined()
                .trimmingCharacters(in: CharacterSet(charactersIn: "."))
        }
        switch error as? DecodingError {
        case .keyNotFound(let key, let context)?:
            let at = path(context)
            return "missing key '\(key.stringValue)'" + (at.isEmpty ? "" : " in \(at)")
        case .typeMismatch(_, let context)?, .valueNotFound(_, let context)?:
            return "wrong type at \(path(context)): \(context.debugDescription)"
        case .dataCorrupted(let context)?:
            let at = path(context)
            return (at.isEmpty ? "" : "\(at): ") + context.debugDescription
        default:
            return error.localizedDescription
        }
    }
}
