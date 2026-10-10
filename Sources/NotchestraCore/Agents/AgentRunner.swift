import Foundation

/// Runs an agent CLI as a child process.
///
/// Process rules (docs/ARQUITETURA.md):
/// - PATH comes from the login shell, plus `NO_COLOR=1` and `TERM=dumb`.
/// - stdin is the null device.
/// - The prompt is a separate argv item; no shell is involved.
/// - On timeout or task cancellation: SIGTERM to the process group, SIGKILL after the grace period.
/// - stdout and stderr are read asynchronously, line by line.
///
/// Exit codes other than zero are not errors here; they are reported in `AgentResult.exitCode`.
public struct AgentRunner: Sendable {
    private let killGracePeriod: Duration
    private let path: @Sendable () async -> String

    public init(
        killGracePeriod: Duration = .seconds(5),
        path: @escaping @Sendable () async -> String = { await LoginShell.shared.path() }
    ) {
        self.killGracePeriod = killGracePeriod
        self.path = path
    }

    /// The PATH the processes get (the login shell's in the app, the test process's in tests).
    public func searchPath() async -> String {
        await path()
    }

    /// Live output lines followed by one `.finished` element. Cancelling the consumer kills the process.
    public func stream(
        _ agent: AgentDefinition, prompt: String, workingDirectory: URL
    ) -> AsyncThrowingStream<AgentRunUpdate, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    let result = try await run(agent, prompt: prompt, workingDirectory: workingDirectory) { line in
                        continuation.yield(.output(line))
                    }
                    continuation.yield(.finished(result))
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    /// Runs the agent to completion. Throws `CancellationError` if the task is cancelled
    /// and `AgentRunnerError.timedOut` when `timeoutSeconds` is exceeded.
    public func run(
        _ agent: AgentDefinition,
        prompt: String,
        workingDirectory: URL,
        onOutput: (@Sendable (AgentOutputLine) -> Void)? = nil
    ) async throws -> AgentResult {
        try Task.checkCancellation()
        let searchPath = await path()
        guard let executableURL = Self.resolveExecutable(agent.executable, searchPath: searchPath) else {
            throw AgentRunnerError.executableNotFound(agent.executable)
        }

        let process = Process()
        process.executableURL = executableURL
        process.arguments = agent.arguments(withPrompt: prompt)
        process.currentDirectoryURL = workingDirectory
        process.environment = Self.environment(path: searchPath, overrides: agent.environment)
        process.standardInput = FileHandle.nullDevice
        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe

        let monitor = ProcessMonitor(onLine: onOutput ?? { _ in })
        monitor.attach(stdoutPipe.fileHandleForReading, stream: .stdout)
        monitor.attach(stderrPipe.fileHandleForReading, stream: .stderr)
        process.terminationHandler = { monitor.processExited($0) }

        let clock = ContinuousClock()
        let start = clock.now
        do {
            try process.run()
        } catch {
            monitor.cancelReading()
            throw AgentRunnerError.launchFailed(executable: executableURL.path, reason: error.localizedDescription)
        }

        let killer = ProcessKiller(pid: process.processIdentifier, gracePeriod: killGracePeriod)
        let timeout = Duration.seconds(agent.timeoutSeconds)
        let timer = Task {
            try await Task.sleep(for: timeout)
            killer.terminate(reason: .timeout)
        }
        // Unstructured on purpose: it must keep waiting for the exit even after cancellation.
        let waiter = Task { await monitor.waitUntilDone() }
        await withTaskCancellationHandler {
            _ = await waiter.value
        } onCancel: {
            killer.terminate(reason: .cancelled)
        }
        timer.cancel()
        let duration = clock.now - start

        let raw = monitor.stdoutText()
        switch killer.reason {
        case .timeout:
            throw AgentRunnerError.timedOut(agentId: agent.id, seconds: agent.timeoutSeconds, partialOutput: raw)
        case .cancelled:
            throw CancellationError()
        case nil:
            break
        }

        let exitCode: Int32 = process.terminationReason == .uncaughtSignal
            ? 128 + process.terminationStatus
            : process.terminationStatus
        let stderr = monitor.stderrText()
        return AgentResult(
            exitCode: exitCode,
            text: Self.extractText(from: raw, spec: agent.output),
            rawOutput: raw,
            duration: duration,
            stderr: stderr,
            reportedError: Self.reportedError(in: raw, spec: agent.output),
            failureMessage: Self.failureMessage(stdout: raw, stderr: stderr, spec: agent.output),
            permissionDenials: Self.permissionDenials(in: raw, spec: agent.output),
            usage: TokenUsage.parse(output: raw, spec: agent.output)
        )
    }

    // MARK: - Helpers

    static func environment(path: String, overrides: [String: String]?) -> [String: String] {
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = path
        env["NO_COLOR"] = "1"
        env["TERM"] = "dumb"
        for (key, value) in overrides ?? [:] { env[key] = value }
        return env
    }

    /// Where `executable` would be found, or nil when it is not installed. Useful to check agents before a run.
    public static func locate(_ executable: String, searchPath: String) -> URL? {
        resolveExecutable(executable, searchPath: searchPath)
    }

    /// Absolute or relative paths (containing `/`) are used as is; bare names are searched in `searchPath`.
    static func resolveExecutable(_ executable: String, searchPath: String) -> URL? {
        let fm = FileManager.default
        if executable.contains("/") {
            let expanded = (executable as NSString).expandingTildeInPath
            let url = URL(fileURLWithPath: expanded).standardizedFileURL
            return fm.isExecutableFile(atPath: url.path) ? url : nil
        }
        for dir in searchPath.split(separator: ":") where !dir.isEmpty {
            let candidate = URL(fileURLWithPath: String(dir)).appendingPathComponent(executable)
            var isDir: ObjCBool = false
            if fm.fileExists(atPath: candidate.path, isDirectory: &isDir), !isDir.boolValue,
               fm.isExecutableFile(atPath: candidate.path) {
                return candidate
            }
        }
        return nil
    }

    /// Text according to `OutputSpec`. If the JSON path is missing, falls back to the clean stdout
    /// so the verdict parser still has something to look at.
    static func extractText(from raw: String, spec: OutputSpec) -> String {
        let clean = ANSI.strip(raw)
        switch spec {
        case .text:
            return clean.trimmingCharacters(in: .whitespacesAndNewlines)
        case .json(let textPath, _, _):
            return JSONTextExtractor.extract(path: textPath, from: clean)
                ?? clean.trimmingCharacters(in: .whitespacesAndNewlines)
        case .streamJSON(let textPath, _, _):
            // Without a result event (killed, or a new format), the text the agent printed along the way.
            return resultValue(path: textPath, in: clean).flatMap(JSONTextExtractor.string)
                ?? StreamJSONParser.displayedText(in: clean)
        }
    }

    /// True when the JSON output (the result event, for stream-json) has `true` at `errorPath`.
    static func reportedError(in raw: String, spec: OutputSpec) -> Bool {
        switch spec {
        case .json(_, let errorPath?, _):
            return JSONTextExtractor.extract(path: errorPath, from: ANSI.strip(raw)) == "true"
        case .streamJSON(_, let errorPath?, _):
            return resultValue(path: errorPath, in: ANSI.strip(raw)).flatMap(JSONTextExtractor.string) == "true"
        default:
            return false
        }
    }

    /// Tool calls refused by the CLI, when the spec says where to find them.
    static func permissionDenials(in raw: String, spec: OutputSpec) -> [PermissionDenial] {
        switch spec {
        case .json(_, _, let path?):
            return PermissionDenial.extract(path: path, from: raw)
        case .streamJSON(_, _, let path?):
            return resultValue(path: path, in: ANSI.strip(raw)).map(PermissionDenial.from) ?? []
        default:
            return []
        }
    }

    /// The value at `path` in the last result event of a stream-json output.
    private static func resultValue(path: String, in output: String) -> Any? {
        StreamJSONParser.resultEvent(in: output).flatMap { JSONTextExtractor.value(at: path, in: $0) }
    }

    /// Longest reason kept in `failureMessage`.
    static let failureMessageLimit = 300

    /// One line explaining a failure. For JSON agents the text at `textPath` (where CLIs like
    /// `claude` put their error message, the result event for stream-json); otherwise the last stderr
    /// line, then the last stdout line (for stream-json, the last error or text line it showed).
    static func failureMessage(stdout: String, stderr: String, spec: OutputSpec) -> String? {
        let cleanStdout = ANSI.strip(stdout)
        var candidate: String?
        switch spec {
        case .json(let textPath, _, _):
            candidate = JSONTextExtractor.extract(path: textPath, from: cleanStdout)
        case .streamJSON(let textPath, _, _):
            candidate = resultValue(path: textPath, in: cleanStdout).flatMap(JSONTextExtractor.string)
        case .text:
            break
        }
        if candidate?.isBlank ?? true { candidate = lastLine(of: ANSI.strip(stderr)) }
        if candidate?.isBlank ?? true, case .streamJSON = spec {
            // The last error the stream showed, else its last line of text; never a raw JSON event.
            let lines = StreamJSONParser.lines(in: cleanStdout)
            candidate = (lines.last { $0.kind == .error } ?? lines.last { $0.kind == .text && !$0.text.isBlank })?.text
        } else if candidate?.isBlank ?? true {
            candidate = lastLine(of: cleanStdout)
        }
        guard let candidate, !candidate.isBlank else { return nil }

        let singleLine = candidate.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard singleLine.count > failureMessageLimit else { return singleLine }
        return String(singleLine.prefix(failureMessageLimit - 1)) + "…"
    }

    private static func lastLine(of text: String) -> String? {
        text.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .last { !$0.isEmpty }
    }
}

private extension String {
    var isBlank: Bool { trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
}

// MARK: - Process plumbing

/// Sends SIGTERM to the process group, then SIGKILL after the grace period.
private final class ProcessKiller: @unchecked Sendable {
    enum Reason { case timeout, cancelled }

    private let pid: pid_t
    private let gracePeriod: Duration
    private let lock = NSLock()
    private var _reason: Reason?

    init(pid: pid_t, gracePeriod: Duration) {
        self.pid = pid
        self.gracePeriod = gracePeriod
    }

    var reason: Reason? { lock.withLock { _reason } }

    func terminate(reason: Reason) {
        let first = lock.withLock {
            guard _reason == nil else { return false }
            _reason = reason
            return true
        }
        guard first else { return }
        // Process puts the child in its own group, so -pid also reaches the agent's subprocesses.
        signal(SIGTERM)
        let pid = pid
        let nanos = UInt64(gracePeriod.components.seconds) * 1_000_000_000
            + UInt64(gracePeriod.components.attoseconds / 1_000_000_000)
        DispatchQueue.global().asyncAfter(deadline: .now() + .nanoseconds(Int(nanos))) {
            kill(-pid, SIGKILL)
            kill(pid, SIGKILL)
        }
    }

    private func signal(_ sig: Int32) {
        kill(-pid, sig)
        kill(pid, sig)
    }
}

/// Collects output from both pipes, splits it into lines and tracks when the process is done.
private final class ProcessMonitor: @unchecked Sendable {
    private enum Event { case eof, exited, forceClose }

    private let lock = NSLock()
    private let onLine: @Sendable (AgentOutputLine) -> Void
    private var buffers: [AgentOutputLine.Stream: Data] = [:]
    private var stdoutData = Data()
    private var stderrData = Data()
    private static let stderrLimit = 64 * 1024
    private var handles: [FileHandle] = []
    private let events: AsyncStream<Event>
    private let eventContinuation: AsyncStream<Event>.Continuation

    /// After the process exits, wait at most this long for pipes to close
    /// (a detached grandchild could keep them open forever).
    private static let pipeDrainTimeout: Duration = .seconds(2)

    init(onLine: @escaping @Sendable (AgentOutputLine) -> Void) {
        self.onLine = onLine
        (events, eventContinuation) = AsyncStream.makeStream(of: Event.self)
    }

    func attach(_ handle: FileHandle, stream: AgentOutputLine.Stream) {
        handles.append(handle)
        handle.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard let self else { return }
            if data.isEmpty {
                handle.readabilityHandler = nil
                self.flush(stream)
                self.eventContinuation.yield(.eof)
            } else {
                self.append(data, stream: stream)
            }
        }
    }

    func cancelReading() {
        for handle in handles { handle.readabilityHandler = nil }
    }

    func processExited(_ process: Process) {
        eventContinuation.yield(.exited)
        let continuation = eventContinuation
        Task {
            try? await Task.sleep(for: Self.pipeDrainTimeout)
            continuation.yield(.forceClose)
        }
    }

    /// Returns when the process exited and both pipes reached EOF (or the drain timeout passed).
    func waitUntilDone() async {
        var eofCount = 0
        var exited = false
        for await event in events {
            switch event {
            case .eof: eofCount += 1
            case .exited: exited = true
            case .forceClose:
                cancelReading()
                flushAll()
                return
            }
            if exited && eofCount >= 2 { return }
        }
    }

    func stdoutText() -> String {
        lock.withLock { String(decoding: stdoutData, as: UTF8.self) }
    }

    func stderrText() -> String {
        lock.withLock { String(decoding: stderrData, as: UTF8.self) }
    }

    private func append(_ data: Data, stream: AgentOutputLine.Stream) {
        let lines: [String] = lock.withLock {
            if stream == .stdout { stdoutData.append(data) }
            if stream == .stderr {
                stderrData.append(data)
                if stderrData.count > Self.stderrLimit { stderrData = Data(stderrData.suffix(Self.stderrLimit)) }
            }
            var buffer = buffers[stream, default: Data()]
            buffer.append(data)
            var lines: [String] = []
            while let newline = buffer.firstIndex(of: 0x0A) {
                lines.append(String(decoding: buffer[buffer.startIndex..<newline], as: UTF8.self))
                buffer = Data(buffer[buffer.index(after: newline)...])
            }
            buffers[stream] = buffer
            return lines
        }
        for line in lines { onLine(AgentOutputLine(stream: stream, text: ANSI.cleanLine(line))) }
    }

    private func flush(_ stream: AgentOutputLine.Stream) {
        let rest: String? = lock.withLock {
            guard let buffer = buffers[stream], !buffer.isEmpty else { return nil }
            buffers[stream] = Data()
            return String(decoding: buffer, as: UTF8.self)
        }
        if let rest { onLine(AgentOutputLine(stream: stream, text: ANSI.cleanLine(rest))) }
    }

    private func flushAll() {
        flush(.stdout)
        flush(.stderr)
    }
}
