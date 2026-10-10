import Foundation

/// The command that runs a project's tests in the test gate (`TestGate`), detected from the files
/// of the project or configured by the user (`AppSettings.testCommands`, `--test-command`).
///
/// Detected commands are argv lists, run without a shell. A configured command is a line typed by
/// the user, so it runs with `/bin/sh -c` (it may chain commands: `npm ci && npm test`).
public struct TestCommand: Codable, Sendable, Equatable {
    public enum Source: String, Codable, Sendable {
        /// From the project's files (`Package.swift`, `package.json`, ...).
        case detected
        /// Typed by the user for this project.
        case configured
    }

    /// Program and arguments, as run.
    public var arguments: [String]
    /// What the user reads: `swift test`, `npm test`, the configured line.
    public var display: String
    public var source: Source
    /// The file that gave it away (`Package.swift`), for \"detectado em Package.swift\".
    public var detectedFrom: String?

    public init(arguments: [String], display: String? = nil, source: Source = .detected, detectedFrom: String? = nil) {
        self.arguments = arguments
        self.display = display ?? arguments.joined(separator: " ")
        self.source = source
        self.detectedFrom = detectedFrom
    }

    /// A line typed by the user, run with `/bin/sh -c`. Nil when it is empty.
    public static func configured(_ line: String) -> TestCommand? {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return TestCommand(arguments: ["/bin/sh", "-c", trimmed], display: trimmed, source: .configured)
    }

    // MARK: Detection

    /// The tests of the project in `directory`, in this order: `swift test` (Package.swift), the
    /// `test` script of package.json (`npm`, `yarn` or `pnpm` by the lock file; `npm install-ci-test`
    /// when node_modules is missing, as in a fresh worktree), `pytest` (or `python3 -m unittest`
    /// when pytest is not installed), `cargo test`, `go test ./...` and `make test`. Nil when the
    /// project shows no tests.
    ///
    /// `isInstalled` says whether a program is in the PATH (`AgentRunner.locate`).
    public static func detect(in directory: URL, isInstalled: (String) -> Bool = { _ in true }) -> TestCommand? {
        let files = Files(directory)
        if files.exists("Package.swift") {
            return TestCommand(arguments: ["swift", "test"], detectedFrom: "Package.swift")
        }
        if let npm = node(files) { return npm }
        if let python = python(files, isInstalled: isInstalled) { return python }
        if files.exists("Cargo.toml") {
            return TestCommand(arguments: ["cargo", "test"], detectedFrom: "Cargo.toml")
        }
        if files.exists("go.mod") {
            return TestCommand(arguments: ["go", "test", "./..."], detectedFrom: "go.mod")
        }
        for name in ["Makefile", "makefile", "GNUmakefile"] where files.exists(name) {
            if files.text(name).map(hasMakeTestTarget) == true {
                return TestCommand(arguments: ["make", "test"], detectedFrom: name)
            }
        }
        return nil
    }

    /// The command for a project: the configured line when there is one, the detected one otherwise.
    public static func resolve(configured: String?, in directory: URL, isInstalled: (String) -> Bool = { _ in true }) -> TestCommand? {
        configured.flatMap(Self.configured) ?? detect(in: directory, isInstalled: isInstalled)
    }

    /// The text npm writes in a new package.json: not a real test script.
    static let npmPlaceholder = "no test specified"

    private static func node(_ files: Files) -> TestCommand? {
        guard let text = files.text("package.json"),
              let json = try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any],
              let scripts = json["scripts"] as? [String: Any],
              let script = scripts["test"] as? String,
              !script.trimmingCharacters(in: .whitespaces).isEmpty,
              !script.contains(npmPlaceholder)
        else { return nil }
        let installed = files.exists("node_modules")
        if files.exists("pnpm-lock.yaml") {
            return TestCommand(
                arguments: installed ? ["pnpm", "test"] : ["/bin/sh", "-c", "pnpm install --frozen-lockfile && pnpm test"],
                display: installed ? "pnpm test" : "pnpm install && pnpm test", detectedFrom: "package.json"
            )
        }
        if files.exists("yarn.lock") {
            return TestCommand(
                arguments: installed ? ["yarn", "test"] : ["/bin/sh", "-c", "yarn install --frozen-lockfile && yarn test"],
                display: installed ? "yarn test" : "yarn install && yarn test", detectedFrom: "package.json"
            )
        }
        if !installed, files.exists("package-lock.json") {
            // `npm ci` then `npm test`, without touching the lock file.
            return TestCommand(arguments: ["npm", "install-ci-test"], display: "npm ci && npm test", detectedFrom: "package.json")
        }
        return TestCommand(arguments: ["npm", "test"], detectedFrom: "package.json")
    }

    private static func python(_ files: Files, isInstalled: (String) -> Bool) -> TestCommand? {
        var marker: String?
        if files.exists("pytest.ini") || files.exists("conftest.py") {
            marker = files.exists("pytest.ini") ? "pytest.ini" : "conftest.py"
        } else if files.text("pyproject.toml")?.contains("[tool.pytest") == true {
            marker = "pyproject.toml"
        } else if files.text("setup.cfg")?.contains("[tool:pytest]") == true {
            marker = "setup.cfg"
        } else if files.text("tox.ini")?.contains("[pytest]") == true {
            marker = "tox.ini"
        } else if let test = files.pythonTestFile() {
            marker = test
        }
        guard let marker else { return nil }
        if isInstalled("pytest") {
            return TestCommand(arguments: ["pytest"], detectedFrom: marker)
        }
        // Plain unittest suites (and most pytest ones without fixtures) still run.
        return TestCommand(arguments: ["python3", "-m", "unittest", "discover", "-v"], display: "python3 -m unittest", detectedFrom: marker)
    }

    /// A `test:` target (also `test: build`), not `test-unit:` nor a variable `test := ...`.
    static func hasMakeTestTarget(_ text: String) -> Bool {
        text.split(separator: "\n", omittingEmptySubsequences: false).contains { line in
            guard line.hasPrefix("test") else { return false }
            let rest = line.dropFirst(4).drop { $0 == " " || $0 == "\t" }
            return rest.hasPrefix(":") && !rest.hasPrefix(":=")
        }
    }

    private struct Files {
        let directory: URL
        init(_ directory: URL) { self.directory = directory }

        func exists(_ name: String) -> Bool {
            FileManager.default.fileExists(atPath: directory.appendingPathComponent(name).path)
        }

        func text(_ name: String) -> String? {
            try? String(contentsOf: directory.appendingPathComponent(name), encoding: .utf8)
        }

        /// `test_*.py` or `*_test.py` at the top or in `tests/` / `test/`.
        func pythonTestFile() -> String? {
            for folder in ["", "tests", "test"] {
                let url = folder.isEmpty ? directory : directory.appendingPathComponent(folder)
                let names = ((try? FileManager.default.contentsOfDirectory(atPath: url.path)) ?? []).sorted()
                if let name = names.first(where: { $0.hasSuffix(".py") && ($0.hasPrefix("test_") || $0.hasSuffix("_test.py")) }) {
                    return folder.isEmpty ? name : "\(folder)/\(name)"
                }
            }
            return nil
        }
    }
}
