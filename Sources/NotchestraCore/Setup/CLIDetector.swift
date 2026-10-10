import Foundation

/// What the first use assistant found for one known CLI.
public struct CLIDetection: Sendable, Equatable, Identifiable {
    public enum Login: Sendable, Equatable {
        /// Logged in, with a short detail ("claude.ai · pro", "Logged in using ChatGPT").
        case loggedIn(detail: String?)
        /// The login check said no, with its last line.
        case loggedOut(detail: String?)
        /// The check failed in a way that does not say (no network, timeout).
        case unknown(detail: String?)
        /// No cheap check for this CLI (arguments not verified on this machine).
        case notChecked
        case notInstalled
    }

    /// The LED next to the CLI.
    public enum Light: Sendable, Equatable {
        /// Installed and logged in: lit in the channel color.
        case ready
        /// Installed but not logged in, or the check did not say: amber.
        case attention
        /// Not installed: off.
        case off
    }

    public let cli: KnownCLI
    public let path: String?
    public let version: String?
    public let login: Login
    /// Models the CLI listed, nil when it has no list command or the list failed.
    public let models: [String]?

    public var id: String { cli.id }

    public init(cli: KnownCLI, path: String?, version: String?, login: Login, models: [String]? = nil) {
        self.cli = cli
        self.path = path
        self.version = version
        self.login = login
        self.models = models
    }

    public var isInstalled: Bool { path != nil }

    public var isLoggedIn: Bool {
        if case .loggedIn = login { true } else { false }
    }

    public var light: Light {
        guard isInstalled else { return .off }
        return isLoggedIn ? .ready : .attention
    }

    /// Whether the assistant picks it by default: installed, arguments verified and not logged out.
    public var isSuggested: Bool {
        guard isInstalled, cli.verified else { return false }
        if case .loggedOut = login { return false }
        return true
    }

    /// Whether the user can pick it at all (installed and with verified arguments).
    public var isSelectable: Bool { isInstalled && cli.verified }
}

/// Looks for the known CLIs in the login shell PATH and checks each one without spending a model
/// turn: `--version`, the login command and the model list. Runs them in parallel, each with a
/// short timeout, so a CLI that hangs does not hold the others.
public struct CLIDetector: Sendable {
    public let clis: [KnownCLI]
    public let searchPath: String
    public let timeoutSeconds: Int
    private let runner: AgentRunner

    /// `searchPath` is the login shell PATH (`LoginShell.shared.path()` in the app).
    public init(clis: [KnownCLI] = KnownCLI.all, searchPath: String, timeoutSeconds: Int = 20, runner: AgentRunner? = nil) {
        self.clis = clis
        self.searchPath = searchPath
        self.timeoutSeconds = timeoutSeconds
        self.runner = runner ?? AgentRunner(killGracePeriod: .seconds(1), path: { searchPath })
    }

    /// One detection per CLI, in the order of `clis`.
    public func detect() async -> [CLIDetection] {
        await withTaskGroup(of: (Int, CLIDetection).self) { group in
            for (index, cli) in clis.enumerated() {
                group.addTask { (index, await detect(cli)) }
            }
            var found: [Int: CLIDetection] = [:]
            for await (index, detection) in group { found[index] = detection }
            return clis.indices.compactMap { found[$0] }
        }
    }

    public func detect(_ cli: KnownCLI) async -> CLIDetection {
        guard let url = AgentRunner.locate(cli.executable, searchPath: searchPath) else {
            return CLIDetection(cli: cli, path: nil, version: nil, login: .notInstalled)
        }
        // agy's login check is its model list: run it once.
        let sharesModels = cli.login != nil && cli.login?.arguments == cli.models?.arguments
        async let version = run(url, cli.versionArguments)
        async let modelRun = run(url, cli.models?.arguments)
        async let loginRun = run(url, sharesModels ? nil : cli.login?.arguments)

        let versionOutput = await version
        let versionLine = versionOutput.flatMap { $0.exitCode == 0 && $0.failure == nil ? AgentVersion.parse(stdout: $0.stdout, stderr: $0.stderr) : nil }
        let modelOutput = await modelRun
        let models = modelOutput.flatMap { output in
            cli.models.flatMap { Self.parseModels(output, format: $0.format) }
        }
        let loginOutput = await loginRun
        let login: CLIDetection.Login
        if let probe = cli.login {
            login = Self.interpret(sharesModels ? modelOutput : loginOutput, probe: probe, models: models)
        } else {
            login = .notChecked
        }
        return CLIDetection(cli: cli, path: url.path, version: versionLine, login: login, models: models)
    }

    // MARK: Interpretation

    struct Output: Sendable, Equatable {
        var exitCode: Int32
        var stdout: String
        var stderr: String
        /// Set when the command did not finish (timeout, could not start).
        var failure: String?
    }

    /// Nil when there is nothing to run (no arguments) or the task was cancelled.
    private func run(_ executable: URL, _ arguments: [String]?) async -> Output? {
        guard let arguments else { return nil }
        let command = AgentDefinition(
            id: "setup-probe", name: "setup probe", executable: executable.path, arguments: arguments,
            timeoutSeconds: timeoutSeconds
        )
        do {
            let result = try await runner.run(command, prompt: "", workingDirectory: FileManager.default.temporaryDirectory)
            return Output(exitCode: result.exitCode, stdout: result.rawOutput, stderr: result.stderr)
        } catch AgentRunnerError.timedOut(_, let seconds, _) {
            return Output(exitCode: -1, stdout: "", stderr: "", failure: "no answer after \(seconds) s")
        } catch let error as AgentRunnerError {
            return Output(exitCode: -1, stdout: "", stderr: "", failure: error.description)
        } catch {
            return nil
        }
    }

    static func interpret(_ output: Output?, probe: KnownCLI.LoginProbe, models: [String]?) -> CLIDetection.Login {
        guard let output else { return .unknown(detail: nil) }
        if let failure = output.failure { return .unknown(detail: failure) }
        let last = lastLine(output)
        switch probe.rule {
        case .exitZero:
            guard output.exitCode == 0 else { return .loggedOut(detail: last) }
            return .loggedIn(detail: detail(output, probe: probe))
        case .jsonTrue(let path):
            guard output.exitCode == 0 || !output.stdout.isEmpty else { return .loggedOut(detail: last) }
            guard let value = JSONTextExtractor.extractValue(path: path, from: output.stdout) else {
                return output.exitCode == 0 ? .unknown(detail: last) : .loggedOut(detail: last)
            }
            guard (value as? Bool) == true else { return .loggedOut(detail: nil) }
            return .loggedIn(detail: detail(output, probe: probe))
        case .listsModels:
            // Without a list the server did not answer: logged out or offline, it does not say which.
            guard output.exitCode == 0, let models, !models.isEmpty else { return .unknown(detail: last) }
            return .loggedIn(detail: nil)
        }
    }

    private static func detail(_ output: Output, probe: KnownCLI.LoginProbe) -> String? {
        if !probe.detailPaths.isEmpty {
            let parts = probe.detailPaths.compactMap { path in
                JSONTextExtractor.extractValue(path: path, from: output.stdout).flatMap(JSONTextExtractor.string)
            }.filter { !$0.isEmpty }
            return parts.isEmpty ? nil : parts.joined(separator: " · ")
        }
        guard probe.showsFirstLine else { return nil }
        return lines(output.stdout).first ?? lines(output.stderr).first
    }

    private static func lastLine(_ output: Output) -> String? {
        lines(output.stderr).last ?? lines(output.stdout).last
    }

    private static func lines(_ text: String) -> [String] {
        ANSI.strip(text).split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .map { $0.count > 120 ? String($0.prefix(119)) + "…" : $0 }
    }

    /// The model ids in a list command's output, nil when nothing could be read.
    static func parseModels(_ output: Output, format: KnownCLI.ModelProbe.Format) -> [String]? {
        guard output.failure == nil, output.exitCode == 0 else { return nil }
        let ids: [String]
        switch format {
        case .kiroJSON:
            guard let list = JSONTextExtractor.extractValue(path: "models", from: output.stdout) as? [Any] else { return nil }
            ids = list.compactMap { ($0 as? [String: Any])?["model_id"] as? String }
        case .firstColumn:
            ids = ANSI.strip(output.stdout).split(whereSeparator: \.isNewline).compactMap { line in
                let first = line.split(whereSeparator: { $0 == "\t" || $0 == " " }).first.map(String.init) ?? ""
                // Skip "Fetching available models..." and other prose: ids have no spaces and a dash or digit.
                let looksLikeId = !first.isEmpty && first == first.lowercased()
                    && first.contains(where: { $0 == "-" || $0.isNumber })
                    && line.contains("\t")
                return looksLikeId ? first : nil
            }
        }
        return ids.isEmpty ? nil : ids
    }
}
