import Foundation
@testable import NotchestraCore

/// Paths and builders shared by tests. Only fake agents from Tests/Fixtures are used.
enum TestSupport {
    static let repoRoot: URL = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent() // Support
        .deletingLastPathComponent() // NotchestraCoreTests
        .deletingLastPathComponent() // Tests
        .deletingLastPathComponent()

    static let fixtures = repoRoot.appendingPathComponent("Tests/Fixtures")

    static func fixture(_ name: String) -> String {
        fixtures.appendingPathComponent(name).path
    }

    /// Runner that uses the test process PATH instead of the login shell, with a short kill grace period.
    static func runner(grace: Duration = .milliseconds(500)) -> AgentRunner {
        let path = ProcessInfo.processInfo.environment["PATH"] ?? "/usr/bin:/bin"
        return AgentRunner(killGracePeriod: grace, path: { path })
    }

    static func agent(
        id: String = "fake",
        script: String,
        output: OutputSpec = .text,
        timeout: Int = 10,
        env: [String: String]? = nil
    ) -> AgentDefinition {
        AgentDefinition(
            id: id, name: id, executable: fixture(script), arguments: ["{prompt}"],
            output: output, timeoutSeconds: timeout, environment: env
        )
    }

    static func isAlive(_ pid: pid_t) -> Bool {
        kill(pid, 0) == 0
    }
}

/// Temporary directory removed on deinit.
final class TempDir {
    let url: URL

    init() throws {
        let raw = FileManager.default.temporaryDirectory
            .appendingPathComponent("notchestra-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: raw, withIntermediateDirectories: true)
        // /var is a symlink to /private/var; use the real path so comparisons with `pwd` and git work.
        guard let real = realpath(raw.path, nil) else { throw CocoaError(.fileNoSuchFile) }
        defer { free(real) }
        url = URL(fileURLWithPath: String(cString: real), isDirectory: true)
    }

    func file(_ name: String) -> URL { url.appendingPathComponent(name) }

    deinit { try? FileManager.default.removeItem(at: url) }
}

/// Thread-safe collector for callbacks.
final class Collector<T: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var _items: [T] = []
    func append(_ item: T) { lock.withLock { _items.append(item) } }
    var items: [T] { lock.withLock { _items } }
}

/// Waits until a fake agent wrote its pid to `file`. The file can exist before the pid is written,
/// so it waits for a parsable number, not just the file.
func waitForPid(_ file: URL, timeout: Duration = .seconds(5)) async throws -> pid_t {
    var pid: pid_t?
    _ = try await waitUntil(timeout: timeout) {
        pid = (try? String(contentsOf: file, encoding: .utf8))
            .flatMap { pid_t($0.trimmingCharacters(in: .whitespacesAndNewlines)) }
        return pid != nil
    }
    guard let pid else { throw CocoaError(.fileReadCorruptFile) }
    return pid
}

/// Polls until `condition` is true or the timeout passes.
func waitUntil(timeout: Duration = .seconds(5), _ condition: () -> Bool) async throws -> Bool {
    let deadline = ContinuousClock.now + timeout
    while ContinuousClock.now < deadline {
        if condition() { return true }
        try await Task.sleep(for: .milliseconds(20))
    }
    return condition()
}
