import Foundation

/// An agent CLI the first use assistant looks for in the PATH, with the cheapest way to read its
/// version, whether it is logged in and which models it offers (none of them spends a model turn).
///
/// Only `verified` CLIs enter agents.json: their arguments were checked with `--help` on the
/// development machine (`docs/AGENTES.md`). The others are detected and shown, but their expected
/// arguments are only documented until someone checks them.
public struct KnownCLI: Sendable, Equatable, Identifiable {
    /// How to tell whether the CLI is logged in.
    public struct LoginProbe: Sendable, Equatable {
        public enum Rule: Sendable, Equatable {
            /// Exit code 0 means logged in (`kiro-cli whoami`, `codex login status`).
            case exitZero
            /// Exit code 0 and `true` at this JSON path (`claude auth status --json` → `loggedIn`).
            case jsonTrue(String)
            /// The models command answered with at least one model (`agy models` asks the server).
            case listsModels
        }

        public let arguments: [String]
        public let rule: Rule
        /// JSON paths shown next to the LED (`authMethod`, `subscriptionType`). Never the e-mail.
        public let detailPaths: [String]
        /// Shows the first line of the output as the detail ("Logged in using ChatGPT").
        public let showsFirstLine: Bool

        public init(arguments: [String], rule: Rule, detailPaths: [String] = [], showsFirstLine: Bool = false) {
            self.arguments = arguments
            self.rule = rule
            self.detailPaths = detailPaths
            self.showsFirstLine = showsFirstLine
        }
    }

    /// How to list the models the CLI accepts.
    public struct ModelProbe: Sendable, Equatable {
        public enum Format: Sendable, Equatable {
            /// `{"models": [{"model_id": "auto"}, ...]}` (`kiro-cli chat --list-models --format json`).
            case kiroJSON
            /// One model per line, the id in the first column (`agy models`).
            case firstColumn
        }

        public let arguments: [String]
        public let format: Format

        public init(arguments: [String], format: Format) {
            self.arguments = arguments
            self.format = format
        }
    }

    public let id: String
    public let name: String
    public let executable: String
    /// Model family for agents.json (`anthropic`, `google`, `openai`, `kiro`).
    public let family: String?
    public let versionArguments: [String]
    public let login: LoginProbe?
    public let models: ModelProbe?
    /// Arguments checked with `--help` on this machine. Only these go into agents.json.
    public let verified: Bool
    /// What to run to log in, shown when the CLI is not logged in.
    public let loginCommand: String?

    public init(
        id: String, name: String, executable: String, family: String?, versionArguments: [String] = ["--version"],
        login: LoginProbe?, models: ModelProbe? = nil, verified: Bool, loginCommand: String?
    ) {
        self.id = id
        self.name = name
        self.executable = executable
        self.family = family
        self.versionArguments = versionArguments
        self.login = login
        self.models = models
        self.verified = verified
        self.loginCommand = loginCommand
    }

    /// The CLIs the assistant looks for, in the order it shows them.
    public static let all: [KnownCLI] = [
        KnownCLI(
            id: "kiro", name: "Kiro CLI", executable: "kiro-cli", family: "kiro",
            login: LoginProbe(arguments: ["whoami"], rule: .exitZero),
            models: ModelProbe(arguments: ["chat", "--list-models", "--format", "json"], format: .kiroJSON),
            verified: true, loginCommand: "kiro-cli login"
        ),
        KnownCLI(
            id: "claude", name: "Claude Code", executable: "claude", family: "anthropic",
            login: LoginProbe(
                arguments: ["auth", "status", "--json"], rule: .jsonTrue("loggedIn"),
                detailPaths: ["authMethod", "subscriptionType"]
            ),
            // `--model` takes the aliases opus, sonnet and haiku; there is no list command.
            verified: true, loginCommand: "claude auth login"
        ),
        KnownCLI(
            id: "codex", name: "Codex", executable: "codex", family: "openai",
            login: LoginProbe(arguments: ["login", "status"], rule: .exitZero, showsFirstLine: true),
            verified: true, loginCommand: "codex login"
        ),
        KnownCLI(
            id: "agy", name: "Antigravity CLI (Gemini)", executable: "agy", family: "google",
            login: LoginProbe(arguments: ["models"], rule: .listsModels),
            models: ModelProbe(arguments: ["models"], format: .firstColumn),
            verified: true, loginCommand: "agy"
        ),
        // Not installed on the development machine: detected and shown, arguments in docs/AGENTES.md.
        KnownCLI(
            id: "cursor", name: "Cursor CLI", executable: "cursor-agent", family: nil,
            login: nil, verified: false, loginCommand: "cursor-agent login"
        ),
        KnownCLI(id: "aider", name: "Aider", executable: "aider", family: nil, login: nil, verified: false, loginCommand: nil),
        KnownCLI(
            id: "opencode", name: "OpenCode", executable: "opencode", family: nil,
            login: nil, verified: false, loginCommand: "opencode auth login"
        ),
        KnownCLI(id: "amp", name: "Amp", executable: "amp", family: nil, login: nil, verified: false, loginCommand: "amp login"),
    ]

    /// The known CLI an agent of agents.json runs, by the executable's file name.
    public static func of(_ agent: AgentDefinition, in list: [KnownCLI] = all) -> KnownCLI? {
        let name = (agent.executable as NSString).lastPathComponent
        return list.first { $0.executable == name }
    }
}
