import Foundation

/// A decision the Notchestra needs from a person. Generic, so any channel (window, island, CLI,
/// later Discord and the phone) can show it and answer with one of the options.
public struct ApprovalRequest: Codable, Sendable, Equatable, Identifiable {
    public enum Kind: String, Codable, Sendable {
        /// The maestro's plan is ready.
        case planApproval
        /// A task failed (no approval, executor failed, merge conflict not resolved).
        case taskFailed
        /// The maestro's final review did not approve after the last correction wave.
        case finalReviewRejected
        /// The tests still fail on the integration branch after the correction wave.
        case testsFailed
    }

    public struct Option: Codable, Sendable, Equatable, Identifiable {
        public enum Role: String, Codable, Sendable {
            /// The expected answer (Aprovar). Channels show it as the main button.
            case primary
            case normal
            /// Stops or throws work away (Cancelar tudo).
            case destructive
        }

        public let id: String
        public let label: String
        public let role: Role

        public init(id: String, label: String, role: Role = .normal) {
            self.id = id
            self.label = label
            self.role = role
        }
    }

    public let id: String
    public let kind: Kind
    /// One line ("Plano pronto · 3 tarefas").
    public let title: String
    /// What the person needs to know to decide.
    public let detail: String
    public let options: [Option]
    public let createdAt: Date
    /// What the request is about, for channels that link back (`orchestraId`, `taskId`).
    public let context: [String: String]

    public init(
        id: String = ApprovalRequest.makeId(), kind: Kind, title: String, detail: String = "",
        options: [Option], createdAt: Date = Date(), context: [String: String] = [:]
    ) {
        self.id = id
        self.kind = kind
        self.title = title
        self.detail = detail
        self.options = options
        self.createdAt = createdAt
        self.context = context
    }

    public func option(id: String) -> Option? {
        options.first { $0.id == id }
    }

    public static func makeId() -> String {
        "apr-" + UUID().uuidString.prefix(8).lowercased()
    }
}

/// The answer to a request: which option, who answered, through which channel and when.
public struct ApprovalResponse: Codable, Sendable, Equatable {
    public let requestId: String
    public let optionId: String
    /// Channel that answered: `window`, `island`, `cli`, `auto` (`--auto-approve`), later `discord`.
    public let channel: String
    /// Person or process, when the channel knows ("breno", a Discord user id).
    public let respondedBy: String?
    public let respondedAt: Date
    /// Free text from the person (why they skipped, for example).
    public let note: String?

    public init(
        requestId: String, optionId: String, channel: String, respondedBy: String? = nil,
        respondedAt: Date = Date(), note: String? = nil
    ) {
        self.requestId = requestId
        self.optionId = optionId
        self.channel = channel
        self.respondedBy = respondedBy
        self.respondedAt = respondedAt
        self.note = note
    }
}
