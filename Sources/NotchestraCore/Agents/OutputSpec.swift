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
}

extension OutputSpec: Codable {
    private enum CodingKeys: String, CodingKey { case format, textPath, errorPath, permissionDenialsPath }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let format = try container.decode(String.self, forKey: .format)
        switch format {
        case "text":
            self = .text
        case "json":
            self = .json(
                textPath: try container.decode(String.self, forKey: .textPath),
                errorPath: try container.decodeIfPresent(String.self, forKey: .errorPath),
                permissionDenialsPath: try container.decodeIfPresent(String.self, forKey: .permissionDenialsPath)
            )
        default:
            throw DecodingError.dataCorruptedError(
                forKey: .format, in: container,
                debugDescription: "Unknown output format '\(format)'. Use 'text' or 'json'."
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
        }
    }
}
