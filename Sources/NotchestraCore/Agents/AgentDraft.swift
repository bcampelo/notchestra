import Foundation

/// Editable fields of one agent, as shown by the agents page. Every field is text, so the user can
/// type anything; `problems` says what is wrong and `makeDefinition` builds the agent when nothing is.
///
/// The id is not editable: past runs, templates and the composer refer to agents by id.
public struct AgentDraft: Sendable, Equatable {
    public enum OutputFormat: String, Sendable, CaseIterable {
        case text, json
        case streamJSON = "stream-json"
    }

    public enum Field: Sendable, Hashable, CaseIterable {
        case name, executable, arguments, timeout, environment, textPath, errorPath, permissionDenialsPath, color
    }

    public enum Problem: Sendable, Equatable {
        case emptyName
        case emptyExecutable
        case missingPromptPlaceholder
        case invalidTimeout
        /// Line number starting at 1.
        case invalidEnvironmentLine(line: Int)
        case invalidEnvironmentKey(String)
        case duplicatedEnvironmentKey(String)
        case emptyTextPath
        case invalidPath(Field)
        /// `color` is not `#RRGGBB`.
        case invalidColor

        public var field: Field {
            switch self {
            case .emptyName: .name
            case .emptyExecutable: .executable
            case .missingPromptPlaceholder: .arguments
            case .invalidTimeout: .timeout
            case .invalidEnvironmentLine, .invalidEnvironmentKey, .duplicatedEnvironmentKey: .environment
            case .emptyTextPath: .textPath
            case .invalidPath(let field): field
            case .invalidColor: .color
            }
        }
    }

    public let id: String
    public var name: String
    public var executable: String
    /// One argv item per line. No shell quoting: each line is passed as is.
    public var argumentsText: String
    public var timeoutText: String
    /// `KEY=VALUE`, one per line. Spaces around the key and the value are dropped.
    public var environmentText: String
    public var outputFormat: OutputFormat
    public var textPath: String
    /// Optional; empty means none.
    public var errorPath: String
    /// Optional; empty means none.
    public var permissionDenialsPath: String
    /// Not edited on the agents page yet; kept as it is in agents.json.
    public let interactiveArguments: [String]?
    /// Not edited on the agents page yet; kept as they are in agents.json.
    public let model: String?
    public let family: String?
    /// Channel color, `#RRGGBB`. Empty means the MASTER default (`AgentChannel.defaultOf`).
    public var colorText: String

    public init(_ agent: AgentDefinition) {
        id = agent.id
        interactiveArguments = agent.interactiveArguments
        model = agent.model
        family = agent.family
        name = agent.name
        colorText = agent.color ?? ""
        executable = agent.executable
        argumentsText = agent.arguments.joined(separator: "\n")
        timeoutText = String(agent.timeoutSeconds)
        environmentText = (agent.environment ?? [:]).sorted { $0.key < $1.key }
            .map { "\($0.key)=\($0.value)" }.joined(separator: "\n")
        switch agent.output {
        case .text:
            outputFormat = .text
            textPath = ""
            errorPath = ""
            permissionDenialsPath = ""
        case .json(let text, let error, let denied), .streamJSON(let text, let error, let denied):
            if case .json = agent.output { outputFormat = .json } else { outputFormat = .streamJSON }
            textPath = text
            errorPath = error ?? ""
            permissionDenialsPath = denied ?? ""
        }
    }

    // MARK: Parsed values

    /// Non-blank lines, trimmed.
    public var arguments: [String] {
        Self.lines(argumentsText)
    }

    /// The text shown as "command" in lists: executable and arguments, `{prompt}` included.
    public var commandLine: String {
        ([executable.trimmed] + arguments).joined(separator: " ")
    }

    public var timeoutSeconds: Int? {
        Int(timeoutText.trimmed).flatMap { $0 > 0 ? $0 : nil }
    }

    /// Nil when there are no lines (the key is then left out of agents.json).
    public var environment: [String: String]? {
        var result: [String: String] = [:]
        for line in Self.lines(environmentText) {
            guard let (key, value) = Self.environmentEntry(line) else { continue }
            result[key] = value
        }
        return result.isEmpty ? nil : result
    }

    public var output: OutputSpec {
        switch outputFormat {
        case .text: .text
        case .json: .json(textPath: textPath.trimmed, errorPath: errorPath.trimmed.nilIfEmpty, permissionDenialsPath: permissionDenialsPath.trimmed.nilIfEmpty)
        case .streamJSON: .streamJSON(textPath: textPath.trimmed, errorPath: errorPath.trimmed.nilIfEmpty, permissionDenialsPath: permissionDenialsPath.trimmed.nilIfEmpty)
        }
    }

    /// The typed color when it is a valid hex (kept as typed, so an untouched agent is not
    /// modified), or nil for the default (also nil while the text is invalid).
    public var color: String? {
        AgentChannel.parseHex(colorText) == nil ? nil : colorText.trimmed
    }

    /// The color shown for this draft: the typed one, or the default of the agent.
    public var channel: AgentChannel {
        color.flatMap(AgentChannel.init(hexString:)) ?? AgentChannel.of(agentId: id, executable: executable, family: family)
    }

    // MARK: Validation

    /// Empty when the draft can be saved.
    public var problems: [Problem] {
        var problems: [Problem] = []
        if name.trimmed.isEmpty { problems.append(.emptyName) }
        if executable.trimmed.isEmpty { problems.append(.emptyExecutable) }
        if !arguments.contains(where: { $0.contains(AgentDefinition.promptPlaceholder) }) {
            problems.append(.missingPromptPlaceholder)
        }
        if timeoutSeconds == nil { problems.append(.invalidTimeout) }
        if !colorText.trimmed.isEmpty, color == nil { problems.append(.invalidColor) }

        var keys = Set<String>()
        for (index, line) in environmentText.components(separatedBy: .newlines).enumerated() where !line.trimmed.isEmpty {
            guard let separator = line.firstIndex(of: "=") else {
                problems.append(.invalidEnvironmentLine(line: index + 1))
                continue
            }
            let key = line[..<separator].trimmingCharacters(in: .whitespaces)
            if !Self.isValidEnvironmentKey(key) {
                problems.append(.invalidEnvironmentKey(key))
            } else if !keys.insert(key).inserted {
                problems.append(.duplicatedEnvironmentKey(key))
            }
        }

        if outputFormat != .text {
            if textPath.trimmed.isEmpty {
                problems.append(.emptyTextPath)
            } else if !Self.isValidPath(textPath.trimmed) {
                problems.append(.invalidPath(.textPath))
            }
            if !errorPath.trimmed.isEmpty, !Self.isValidPath(errorPath.trimmed) {
                problems.append(.invalidPath(.errorPath))
            }
            if !permissionDenialsPath.trimmed.isEmpty, !Self.isValidPath(permissionDenialsPath.trimmed) {
                problems.append(.invalidPath(.permissionDenialsPath))
            }
        }
        return problems
    }

    public func problems(for field: Field) -> [Problem] {
        problems.filter { $0.field == field }
    }

    public var isValid: Bool { problems.isEmpty }

    /// The edited agent, or nil while there are problems.
    public func makeDefinition() -> AgentDefinition? {
        guard isValid, let timeoutSeconds else { return nil }
        return AgentDefinition(
            id: id, name: name.trimmed, executable: executable.trimmed, arguments: arguments,
            output: output, timeoutSeconds: timeoutSeconds, environment: environment,
            interactiveArguments: interactiveArguments, model: model, family: family, color: color
        )
    }

    /// True when saving would change `original` (also true while the draft is invalid and differs).
    public func isModified(from original: AgentDefinition) -> Bool {
        if let definition = makeDefinition() { return definition != original }
        return self != AgentDraft(original)
    }

    // MARK: Helpers

    private static func lines(_ text: String) -> [String] {
        text.components(separatedBy: .newlines).map(\.trimmed).filter { !$0.isEmpty }
    }

    private static func environmentEntry(_ line: String) -> (String, String)? {
        guard let separator = line.firstIndex(of: "=") else { return nil }
        let key = line[..<separator].trimmingCharacters(in: .whitespaces)
        guard isValidEnvironmentKey(key) else { return nil }
        return (key, line[line.index(after: separator)...].trimmingCharacters(in: .whitespaces))
    }

    static func isValidEnvironmentKey(_ key: String) -> Bool {
        guard let first = key.unicodeScalars.first, first == "_" || (first.isASCII && CharacterSet.letters.contains(first))
        else { return false }
        return key.unicodeScalars.allSatisfy { $0 == "_" || ($0.isASCII && CharacterSet.alphanumerics.contains($0)) }
    }

    /// Dot separated keys (`result`, `data.items.0.text`), none of them empty or with spaces.
    static func isValidPath(_ path: String) -> Bool {
        path.split(separator: ".", omittingEmptySubsequences: false)
            .allSatisfy { !$0.isEmpty && !$0.contains(where: \.isWhitespace) }
    }
}

private extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
