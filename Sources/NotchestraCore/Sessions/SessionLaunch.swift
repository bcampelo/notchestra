import Foundation

/// Everything needed to start an agent in a pseudo-terminal: absolute executable, argv, environment
/// and folder. Built from the agent definition with the login shell PATH, like `AgentRunner`, but for
/// a real terminal: colors on, `TERM=xterm-256color`.
///
/// The terminal starts the program with `execve`, which does not search the PATH, so the executable
/// is resolved here.
public struct SessionLaunch: Sendable, Equatable {
    public let executable: String
    public let arguments: [String]
    /// `KEY=VALUE` entries, sorted by key.
    public let environment: [String]
    public let workingDirectory: String

    public init(executable: String, arguments: [String], environment: [String], workingDirectory: String) {
        self.executable = executable
        self.arguments = arguments
        self.environment = environment
        self.workingDirectory = workingDirectory
    }

    /// What the terminal shows as the command: executable name and arguments. Long arguments (a
    /// system prompt, a first message) are cut to their first words, on one line.
    public var commandLine: String {
        ([URL(fileURLWithPath: executable).lastPathComponent] + arguments.map(Self.short)).joined(separator: " ")
    }

    static func short(_ argument: String) -> String {
        let line = argument.split(whereSeparator: \.isNewline).first.map(String.init) ?? argument
        guard line.count > 40 || line.count < argument.count else { return argument }
        return "\"" + line.prefix(36).trimmingCharacters(in: .whitespaces) + "…\""
    }

    public enum Problem: Error, Sendable, Equatable {
        case executableNotFound(String)
        case folderNotFound(String)
    }

    /// Variables dropped from the app environment: they describe the app's own process (no colors,
    /// dumb terminal, Xcode) and would change how the agent draws in the terminal.
    static let droppedVariables: Set<String> = ["NO_COLOR", "TERM", "COLORTERM", "TERM_PROGRAM", "TERM_PROGRAM_VERSION", "TERM_SESSION_ID", "COLUMNS", "LINES"]

    /// Resolves the executable in `searchPath` (use `LoginShell.shared.path()` in the app) and builds
    /// the environment from `baseEnvironment` (the app's), with the agent's `environment` on top.
    /// `start` adds arguments after `interactiveArguments` (system prompt, resume, first message).
    public static func make(
        agent: AgentDefinition,
        directory: String,
        searchPath: String,
        start: InteractiveStart = .plain,
        baseEnvironment: [String: String] = ProcessInfo.processInfo.environment
    ) throws(Problem) -> SessionLaunch {
        let folder = NotchestraPaths.resolve(directory.trimmingCharacters(in: .whitespaces))
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: folder.path, isDirectory: &isDir), isDir.boolValue else {
            throw .folderNotFound(folder.path)
        }
        guard let executable = AgentRunner.locate(agent.executable, searchPath: searchPath) else {
            throw .executableNotFound(agent.executable)
        }

        var env = baseEnvironment.filter { !droppedVariables.contains($0.key) && !$0.key.hasPrefix("XPC_") && !$0.key.hasPrefix("__CF") }
        env["PATH"] = searchPath
        env["TERM"] = "xterm-256color"
        env["COLORTERM"] = "truecolor"
        env["TERM_PROGRAM"] = "Notchestra"
        if env["LANG"]?.isEmpty ?? true { env["LANG"] = "en_US.UTF-8" }
        env["PWD"] = folder.path
        for (key, value) in agent.environment ?? [:] { env[key] = value }

        return SessionLaunch(
            executable: executable.path,
            arguments: (agent.interactiveArguments ?? []) + start.arguments,
            environment: env.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" },
            workingDirectory: folder.path
        )
    }
}
