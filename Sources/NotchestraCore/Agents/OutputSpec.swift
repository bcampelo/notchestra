/// How to extract the useful text from an agent's stdout.
public enum OutputSpec: Sendable, Equatable {
    /// Use stdout as is (ANSI sequences removed).
    case text
    /// Parse stdout as JSON and read the string at `textPath` (dot separated, numbers index arrays).
    /// When `errorPath` points to `true`, the run counts as failed even with exit code 0
    /// (for example `is_error` in `claude --output-format json`).
    /// `permissionDenialsPath` points to a list of tool calls the CLI refused to run
    /// (`permission_denials` in `claude`); they become warnings, not failures.
    case json(textPath: String, errorPath: String? = nil, permissionDenialsPath: String? = nil)
    /// One JSON event per stdout line (`claude -p --output-format stream-json --verbose`,
    /// `agy -p --output-format stream-json`). Each event becomes display lines while the agent works
    /// (`StreamJSONParser`); the paths are read from the last `result` event.
    case streamJSON(textPath: String, errorPath: String? = nil, permissionDenialsPath: String? = nil)

    /// The paths of `json` and `streamJSON`; nil for `text`.
    public var paths: (text: String, error: String?, permissionDenials: String?)? {
        switch self {
        case .text: nil
        case .json(let text, let error, let denied), .streamJSON(let text, let error, let denied): (text, error, denied)
        }
    }

    /// True for the formats whose raw stdout is JSON and is kept in `*-raw-output.txt`.
    public var isStructured: Bool { paths != nil }
}

extension OutputSpec: Codable {
    private enum CodingKeys: String, CodingKey { case format, textPath, errorPath, permissionDenialsPath }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let format = try container.decode(String.self, forKey: .format)
        switch format {
        case "text":
            self = .text
        case "json", "stream-json":
            let text = try container.decode(String.self, forKey: .textPath)
            let error = try container.decodeIfPresent(String.self, forKey: .errorPath)
            let denied = try container.decodeIfPresent(String.self, forKey: .permissionDenialsPath)
            self = format == "json"
                ? .json(textPath: text, errorPath: error, permissionDenialsPath: denied)
                : .streamJSON(textPath: text, errorPath: error, permissionDenialsPath: denied)
        default:
            throw DecodingError.dataCorruptedError(
                forKey: .format, in: container,
                debugDescription: "Unknown output format '\(format)'. Use 'text', 'json' or 'stream-json'."
            )
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .text:
            try container.encode("text", forKey: .format)
        case .json(let textPath, let errorPath, let deniedPath):
            try container.encode("json", forKey: .format)
            try container.encode(textPath, forKey: .textPath)
            try container.encodeIfPresent(errorPath, forKey: .errorPath)
            try container.encodeIfPresent(deniedPath, forKey: .permissionDenialsPath)
        case .streamJSON(let textPath, let errorPath, let deniedPath):
            try container.encode("stream-json", forKey: .format)
            try container.encode(textPath, forKey: .textPath)
            try container.encodeIfPresent(errorPath, forKey: .errorPath)
            try container.encodeIfPresent(deniedPath, forKey: .permissionDenialsPath)
        }
    }
}
