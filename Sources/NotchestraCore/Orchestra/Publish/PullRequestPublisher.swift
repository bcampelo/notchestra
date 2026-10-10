import Foundation

/// Opens the pull request of a finished orchestra with the `gh` CLI: pushes the integration branch
/// to the GitHub remote and runs `gh pr create`. Nothing is pushed until `open` is called (the
/// \"Abrir PR\" click, `notchestra orchestras pr`, or the auto-open setting).
public struct PullRequestPublisher: Sendable {
    /// What is missing to open a pull request.
    public enum Readiness: Sendable, Equatable {
        case ready(remoteName: String, remote: GitHubRemote)
        /// `gh` is not in the PATH.
        case ghMissing
        /// `gh auth status` failed; the last line it printed.
        case notLoggedIn(String?)
        /// No remote points to github.com (the remotes found, maybe none).
        case noGitHubRemote(remotes: [String])
        /// The folder is not a git repository any more.
        case notARepository

        public var isReady: Bool {
            if case .ready = self { true } else { false }
        }

        /// One line in English for the CLI.
        public var description: String {
            switch self {
            case .ready(let name, let remote): "Ready: \(name) is \(remote.slug) on GitHub."
            case .ghMissing: "The GitHub CLI (gh) is not installed. Install it with `brew install gh`."
            case .notLoggedIn(let reason): "gh is not logged in. Run `gh auth login`." + (reason.map { " (\($0))" } ?? "")
            case .noGitHubRemote(let remotes):
                remotes.isEmpty ? "The project has no git remote. Add one on GitHub with `git remote add origin …`."
                    : "No remote of the project is on github.com (\(remotes.joined(separator: ", ")))."
            case .notARepository: "The project folder is not a git repository."
            }
        }
    }

    public enum PublishError: Error, Sendable, Equatable, CustomStringConvertible {
        case notReady(Readiness)
        case notFinished
        case noBranch
        case failed(command: String, message: String)

        public var description: String {
            switch self {
            case .notReady(let readiness): readiness.description
            case .notFinished: "The orchestra has not finished yet."
            case .noBranch: "The orchestra has no integration branch (it never ran a task)."
            case .failed(let command, let message): "\(command) failed: \(message)"
            }
        }
    }

    let runner: AgentRunner
    /// The `gh` executable (a fake one in tests).
    let gh: String

    public init(runner: AgentRunner = AgentRunner(), gh: String = "gh") {
        self.runner = runner
        self.gh = gh
    }

    // MARK: Check

    /// gh installed, logged in, and a remote on github.com (`origin` first).
    public func check(repository: URL) async -> Readiness {
        let git = Git(runner: runner, directory: repository)
        guard (try? await git.isRepository()) == true else { return .notARepository }
        let names = ((try? await git.run(["remote"])) ?? "").split(separator: "\n").map(String.init)
        var urls: [String] = []
        var found: (String, GitHubRemote)?
        for name in names.sorted(by: { ($0 == "origin" ? 0 : 1, $0) < ($1 == "origin" ? 0 : 1, $1) }) {
            guard let url = try? await git.run(["remote", "get-url", name]) else { continue }
            urls.append("\(name) \(url)")
            if found == nil, let remote = GitHubRemote.parse(url) { found = (name, remote) }
        }
        let path = await runner.searchPath()
        guard AgentRunner.locate(gh, searchPath: path) != nil else { return .ghMissing }
        guard let (name, remote) = found else { return .noGitHubRemote(remotes: urls) }
        let auth = try? await ghRun(["auth", "status", "--hostname", GitHubRemote.host], in: repository)
        guard let auth, auth.exitCode == 0 else {
            return .notLoggedIn(auth.flatMap { Self.lastLine($0.stderr) ?? Self.lastLine($0.rawOutput) })
        }
        return .ready(remoteName: name, remote: remote)
    }

    // MARK: Open

    /// Pushes the integration branch and opens the pull request against the branch the orchestra
    /// started from (`baseBranch`, or the remote's default branch). An open pull request of the
    /// same branch is reused.
    public func open(
        repository: URL, branch: String, base: String?, title: String, body: String
    ) async throws -> PullRequestInfo {
        let readiness = await check(repository: repository)
        guard case .ready(let remoteName, let remote) = readiness else { throw PublishError.notReady(readiness) }
        let git = Git(runner: runner, directory: repository)
        do {
            try await git.run(["push", remoteName, "\(branch):refs/heads/\(branch)"])
        } catch let error as ReviewLoopError {
            throw PublishError.failed(command: "git push \(remoteName) \(branch)", message: Self.message(of: error))
        }
        let target = try await baseBranch(base, remote: remote, in: repository)

        let existing = try? await ghRun(
            ["pr", "view", branch, "--repo", remote.slug, "--json", "url,number,state", "--jq", "select(.state == \"OPEN\") | .url"],
            in: repository
        )
        if let existing, existing.exitCode == 0, let url = Self.url(in: existing.rawOutput) {
            return PullRequestInfo(url: url, branch: branch, base: target, existed: true)
        }

        let file = FileManager.default.temporaryDirectory.appendingPathComponent("notchestra-pr-\(UUID().uuidString).md")
        try Data(body.utf8).write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        let created = try await ghRun(
            ["pr", "create", "--repo", remote.slug, "--base", target, "--head", branch, "--title", title, "--body-file", file.path],
            in: repository
        )
        guard created.exitCode == 0, let url = Self.url(in: created.rawOutput) else {
            throw PublishError.failed(
                command: "gh pr create", message: Self.lastLine(created.stderr) ?? Self.lastLine(created.rawOutput) ?? "exit \(created.exitCode)"
            )
        }
        return PullRequestInfo(url: url, branch: branch, base: target)
    }

    /// The orchestra's own base, or the default branch gh reports, or `main`.
    private func baseBranch(_ base: String?, remote: GitHubRemote, in repository: URL) async throws -> String {
        if let base, !base.isEmpty { return base }
        let view = try? await ghRun(
            ["repo", "view", remote.slug, "--json", "defaultBranchRef", "--jq", ".defaultBranchRef.name"], in: repository
        )
        if let view, view.exitCode == 0, let name = Self.lastLine(view.rawOutput) { return name }
        return "main"
    }

    private func ghRun(_ arguments: [String], in directory: URL) async throws -> AgentResult {
        let command = AgentDefinition(
            id: "gh", name: "gh", executable: gh, arguments: arguments, timeoutSeconds: 120,
            environment: ["GH_PROMPT_DISABLED": "1", "GH_NO_UPDATE_NOTIFIER": "1", "GIT_TERMINAL_PROMPT": "0"]
        )
        do {
            return try await runner.run(command, prompt: "", workingDirectory: directory)
        } catch let error as AgentRunnerError {
            throw PublishError.failed(command: "gh " + (arguments.prefix(2).joined(separator: " ")), message: error.description)
        }
    }

    static func url(in output: String) -> String? {
        output.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
            .last { $0.hasPrefix("https://") }
    }

    static func lastLine(_ text: String) -> String? {
        text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.last { !$0.isEmpty }
    }

    private static func message(of error: ReviewLoopError) -> String {
        if case .gitFailed(_, let output) = error { return lastLine(output) ?? output }
        return String(describing: error)
    }
}

extension PullRequestPublisher {
    /// Opens the pull request of a finished orchestra and saves it in its `orchestra.json`.
    public func open(
        orchestraId: String, store: OrchestraStore, catalog: AgentCatalog, profiles: ModelProfiles
    ) async throws -> PullRequestInfo {
        let record = try store.record(id: orchestraId)
        let state = try store.state(id: orchestraId)
        guard record.finishedAt != nil, state.isFinished else { throw PublishError.notFinished }
        guard let branch = record.integrationBranch ?? state.integrationBranch else { throw PublishError.noBranch }
        let summary = OrchestraSummary.make(state: state, catalog: catalog, profiles: profiles)
        let info = try await open(
            repository: URL(fileURLWithPath: record.config.workingDirectory), branch: branch,
            base: record.baseBranch ?? state.baseBranch, title: PullRequestBody.title(request: record.config.request),
            body: PullRequestBody.make(state: state, summary: summary, catalog: catalog)
        )
        try store.setPullRequest(info, id: orchestraId)
        return info
    }
}
