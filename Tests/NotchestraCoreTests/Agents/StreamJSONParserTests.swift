import Foundation
import Testing
@testable import NotchestraCore

@Suite struct StreamJSONParserTests {
    private func events(_ name: String) throws -> String {
        try String(contentsOfFile: TestSupport.fixture("stream-json/\(name)"), encoding: .utf8)
    }

    private func pairs(_ lines: [AgentDisplayLine]) -> [String] {
        lines.map { "\($0.kind.rawValue): \($0.text)" }
    }

    // MARK: "type" events (claude)

    @Test func claudeEventsBecomeTypedLines() throws {
        let lines = StreamJSONParser.lines(in: try events("claude-review.jsonl"), workingDirectory: "/tmp/project")
        #expect(pairs(lines) == [
            "text: I'll inspect the changes since the base commit.",
            "command: $ git diff --stat HEAD~1",
            "tool: • Read Sources/A.swift",
            "command: $ swift test",
            "error: ✗ error: no tests found …",
            "tool: ✎ Edit Sources/A.swift",
            "error: ✗ Claude requested permissions to use Edit, but you haven't granted it yet.",
            "text: The change does what the task asks.",
            "text: ",
            "text: <<<NOTCHESTRA_VERDICT",
            #"text: {"approved": true, "summary": "All criteria met.", "issues": []}"#,
            "text: NOTCHESTRA_VERDICT>>>",
        ])
    }

    @Test func pathsOutsideTheFolderStayAbsolute() {
        var parser = StreamJSONParser(workingDirectory: "/tmp/project")
        func read(_ path: String) -> String {
            #"{"type":"assistant","message":{"content":[{"type":"tool_use","name":"Read","input":{"file_path":"\#(path)"}}]}}"#
        }
        #expect(pairs(parser.consume(read("/etc/hosts"))) == ["tool: • Read /etc/hosts"])
        #expect(pairs(parser.consume(read("/tmp/projectX/a"))) == ["tool: • Read /tmp/projectX/a"])
        #expect(pairs(parser.consume(read("/private/tmp/project/a"))) == ["tool: • Read a"], "/private is the same folder")
    }

    @Test func toolWithoutAKnownInputShowsOnlyItsName() {
        var parser = StreamJSONParser()
        let line = #"{"type":"assistant","message":{"content":[{"type":"tool_use","name":"TodoWrite","input":{"todos":[]}}]}}"#
        #expect(pairs(parser.consume(line)) == ["tool: • TodoWrite"], "not an edit of a file")
    }

    @Test func multilineCommandsAndLongLinesAreCut() {
        var parser = StreamJSONParser()
        let multiline = #"{"type":"assistant","message":{"content":[{"type":"tool_use","name":"Bash","input":{"command":"cd x\nswift build"}}]}}"#
        #expect(pairs(parser.consume(multiline)) == ["command: $ cd x …"])
        let long = String(repeating: "a", count: 500)
        let event = #"{"type":"assistant","message":{"content":[{"type":"tool_use","name":"Bash","input":{"command":"\#(long)"}}]}}"#
        let text = parser.consume(event)[0].text
        #expect(text.count == StreamJSONParser.maxLineLength)
        #expect(text.hasSuffix("…"))
    }

    @Test func successfulResultsAndOtherEventsAreNotShown() {
        var parser = StreamJSONParser()
        #expect(parser.consume(#"{"type":"system","subtype":"init","tools":["Bash"]}"#).isEmpty)
        #expect(parser.consume(#"{"type":"rate_limit_event","rate_limit_info":{}}"#).isEmpty)
        #expect(parser.consume(#"{"type":"user","message":{"content":[{"type":"tool_result","content":"ok","is_error":false}]}}"#).isEmpty)
        #expect(parser.consume(#"{"type":"result","is_error":false,"result":"done"}"#).isEmpty)
    }

    @Test func resultWithIsErrorIsAnErrorLine() throws {
        let lines = StreamJSONParser.lines(in: try events("claude-error.jsonl"))
        #expect(pairs(lines) == [
            "text: Checking the project.",
            "error: ✗ Failed to authenticate. API Error: 401 OAuth token has expired.",
        ])
    }

    @Test func toolResultErrorWithBlocksShowsTheFirstText() {
        var parser = StreamJSONParser()
        let line = #"{"type":"user","message":{"content":[{"type":"tool_result","is_error":true,"content":[{"type":"text","text":"Exit code 2\nmore"}]}]}}"#
        #expect(pairs(parser.consume(line)) == ["error: ✗ Exit code 2 …"])
    }

    // MARK: Lines that are not events

    @Test func brokenEventsAndPlainLinesBecomeText() {
        var parser = StreamJSONParser()
        #expect(pairs(parser.consume(#"{"type":"assistant","message":{"content":[{"type":"te"#))
            == [#"text: {"type":"assistant","message":{"content":[{"type":"te"#])
        #expect(pairs(parser.consume("  Warning: something odd  ")) == ["text:   Warning: something odd"])
        #expect(pairs(parser.consume("[1, 2]")) == ["text: [1, 2]"])
        #expect(parser.consume("   ").isEmpty)
        #expect(parser.consume(#"{"unknown": true}"#).isEmpty, "a JSON object of an unknown shape shows nothing")
    }

    // MARK: "event" events (agy)

    @Test func agyEventsBecomeTypedLines() throws {
        let lines = StreamJSONParser.lines(in: try events("agy-review.jsonl"), workingDirectory: "/tmp/project/")
        #expect(pairs(lines) == [
            "command: $ git diff HEAD~1",
            "tool: • view_file a.txt",
            #"error: ✗ permission check failed for unsandboxed "rm a.txt": user denied permission to run command: …"#,
            "text: The change is fine.",
            "text: <<<NOTCHESTRA_VERDICT",
            #"text: {"approved": true, "summary": "All criteria met.", "issues": []}"#,
            "text: NOTCHESTRA_VERDICT>>>",
        ])
    }

    @Test func agyTextDeltasWaitForTheEndOfTheLine() {
        var parser = StreamJSONParser()
        func delta(_ text: String, state: String = "ACTIVE") -> String {
            #"{"event":"step_update","step_update":{"state":"\#(state)","step_type":"agent_response","text_delta":"\#(text)"}}"#
        }
        #expect(parser.consume(delta("Hel")).isEmpty)
        #expect(pairs(parser.consume(delta(#"lo\nwor"#))) == ["text: Hello"])
        #expect(pairs(parser.finish()) == ["text: wor"], "the end of the stream flushes the rest")
        #expect(parser.finish().isEmpty)
        #expect(parser.consume(delta("a")).isEmpty)
        #expect(pairs(parser.consume(#"{"event":"step_update","step_update":{"state":"ACTIVE","step_type":"tool","tool_name":"run_command","tool_info":{"parameters":{"CommandLine":"ls"}}}}"#))
            == ["text: a", "command: $ ls"], "a tool step flushes the text before it")
    }

    @Test func agyResultThatFailedIsAnErrorLine() {
        var parser = StreamJSONParser()
        #expect(pairs(parser.consume(#"{"event":"result","result":{"status":"ERROR","response":""}}"#)) == ["error: ✗ Status ERROR"])
        #expect(parser.consume(#"{"event":"result","result":{"status":"SUCCESS","response":"x"}}"#).isEmpty)
    }

    // MARK: Result

    @Test func resultComesFromTheLastResultEvent() throws {
        let claude = try events("claude-review.jsonl")
        let spec = OutputSpec.streamJSON(textPath: "result", errorPath: "is_error", permissionDenialsPath: "permission_denials")
        let text = AgentRunner.extractText(from: claude, spec: spec)
        #expect(text.hasPrefix("The change does what the task asks."))
        #expect(try VerdictParser.parse(text).approved)
        #expect(!AgentRunner.reportedError(in: claude, spec: spec))
        #expect(AgentRunner.permissionDenials(in: claude, spec: spec) == [PermissionDenial(tool: "Edit", detail: "/tmp/project/Sources/A.swift")])

        let agy = try events("agy-review.jsonl")
        let agySpec = OutputSpec.streamJSON(textPath: "result.response", permissionDenialsPath: "result.denied_actions")
        #expect(try VerdictParser.parse(AgentRunner.extractText(from: agy, spec: agySpec)).approved)
        #expect(AgentRunner.permissionDenials(in: agy, spec: agySpec) == [PermissionDenial(tool: "RunCommand", detail: "command")])
    }

    @Test func isErrorInTheResultIsAReportedError() throws {
        let output = try events("claude-error.jsonl")
        let spec = OutputSpec.streamJSON(textPath: "result", errorPath: "is_error")
        #expect(AgentRunner.reportedError(in: output, spec: spec))
        #expect(AgentRunner.failureMessage(stdout: output, stderr: "", spec: spec)
            == "Failed to authenticate. API Error: 401 OAuth token has expired.")
        #expect(!AgentRunner.reportedError(in: output, spec: .streamJSON(textPath: "result")), "without errorPath nothing is flagged")
    }

    @Test func withoutAResultTheTextShownIsTheAnswer() throws {
        let output = try events("claude-no-result.jsonl")
        let spec = OutputSpec.streamJSON(textPath: "result", errorPath: "is_error", permissionDenialsPath: "permission_denials")
        #expect(StreamJSONParser.resultEvent(in: output) == nil)
        let text = AgentRunner.extractText(from: output, spec: spec)
        #expect(try VerdictParser.parse(text).summary == "Fine.")
        #expect(text.hasPrefix("Looks good."))
        #expect(!AgentRunner.reportedError(in: output, spec: spec))
        #expect(AgentRunner.permissionDenials(in: output, spec: spec).isEmpty)
    }

    @Test func failureMessageNeverIsARawEvent() {
        let output = #"{"type":"system","subtype":"init"}"# + "\n" + #"{"type":"assistant","message":{"content":[{"type":"text","text":"Gave up here."}]}}"#
        #expect(AgentRunner.failureMessage(stdout: output, stderr: "", spec: .streamJSON(textPath: "result")) == "Gave up here.")
        #expect(AgentRunner.failureMessage(stdout: output, stderr: "boom\n", spec: .streamJSON(textPath: "result")) == "boom")
    }

    // MARK: OutputSpec

    @Test func streamJSONSpecRoundTrips() throws {
        let json = #"{"format": "stream-json", "textPath": "result", "errorPath": "is_error"}"#
        let spec = try JSONDecoder().decode(OutputSpec.self, from: Data(json.utf8))
        #expect(spec == .streamJSON(textPath: "result", errorPath: "is_error"))
        let encoded = String(decoding: try JSONEncoder().encode(spec), as: UTF8.self)
        #expect(encoded.contains(#""format":"stream-json""#))
        #expect(try JSONDecoder().decode(OutputSpec.self, from: Data(encoded.utf8)) == spec)
        #expect(spec.isStructured)
        #expect(!OutputSpec.text.isStructured)
    }

    @Test func draftKeepsTheStreamFormat() {
        let agent = AgentDefinition(
            id: "c", name: "C", executable: "claude", arguments: ["-p", "{prompt}"],
            output: .streamJSON(textPath: "result", errorPath: "is_error"), timeoutSeconds: 10
        )
        var draft = AgentDraft(agent)
        #expect(draft.outputFormat == .streamJSON)
        #expect(draft.makeDefinition() == agent)
        draft.textPath = " "
        #expect(draft.problems == [.emptyTextPath])
    }

    @Test func catalogChecksTheStreamPaths() {
        let catalog = AgentCatalog(agents: [
            AgentDefinition(id: "c", name: "C", executable: "c", arguments: ["{prompt}"], output: .streamJSON(textPath: ""), timeoutSeconds: 1),
        ])
        #expect(catalog.validate() == ["Agent 'c': output.textPath is empty."])
    }
}

/// The fake stream-json agent through the runner and the review-loop.
@Suite struct StreamJSONAgentTests {
    private let spec = OutputSpec.streamJSON(textPath: "result", errorPath: "is_error", permissionDenialsPath: "permission_denials")

    @Test func runnerKeepsTheRawStreamAndExtractsTheResult() async throws {
        let dir = try TempDir()
        let agent = TestSupport.agent(script: "fake-stream-json.sh", output: spec)
        let result = try await TestSupport.runner().run(agent, prompt: "review", workingDirectory: dir.url)
        #expect(result.exitCode == 0)
        #expect(!result.failed)
        #expect(result.rawOutput.split(separator: "\n").count == 13)
        #expect(try VerdictParser.parse(result.text).approved)
        #expect(result.permissionDenials.map(\.tool) == ["Edit"])
    }

    @Test func runnerFlagsIsError() async throws {
        let dir = try TempDir()
        let agent = TestSupport.agent(
            script: "fake-stream-json.sh", output: spec,
            env: ["FAKE_EVENTS": TestSupport.fixture("stream-json/claude-error.jsonl")]
        )
        let result = try await TestSupport.runner().run(agent, prompt: "review", workingDirectory: dir.url)
        #expect(result.exitCode == 0)
        #expect(result.failed)
        #expect(result.failureMessage == "Failed to authenticate. API Error: 401 OAuth token has expired.")
    }

    @Test func reviewLoopShowsTypedLinesLiveAndStoresTheRawStream() async throws {
        let f = try ReviewLoopFixture()
        let catalog = f.catalog(reviewerScript: "fake-stream-json.sh", reviewerOutput: spec)
        let events = try await f.run(f.config(), catalog)
        #expect(events.last == .runFinished(.approved))

        let lines = events.compactMap { event -> (String, AgentDisplayLine.Kind)? in
            if case .agentOutput("rev", let line, .stdout, let kind) = event { (line, kind) } else { nil }
        }
        #expect(lines.first?.0 == "I'll inspect the changes since the base commit.")
        #expect(lines.contains { $0.0 == "$ swift test" && $0.1 == .command })
        #expect(lines.contains { $0.1 == .error && $0.0.hasPrefix("✗ error: no tests found") })
        #expect(lines.contains { $0.0 == "NOTCHESTRA_VERDICT>>>" && $0.1 == .text })
        #expect(!lines.contains { $0.0.contains(#""type""#) }, "raw events must not reach the event stream")
        #expect(events.contains(.agentOutput(agentId: "rev", line: "fake-stream-json: starting", stream: .stderr)))
        #expect(events.contains(.warning(.permissionDenied(
            agentId: "rev", role: .reviewer, round: 1,
            denials: [PermissionDenial(tool: "Edit", detail: "/tmp/project/Sources/A.swift")]
        ))))

        // The raw stream stays on disk; events.jsonl keeps the kinds.
        let dir = f.store.roundDirectory(for: "20261007-120000-test", round: 1)
        let raw = try String(contentsOf: dir.appendingPathComponent("reviewer-raw-output.txt"), encoding: .utf8)
        #expect(raw.contains(#""type":"result""#))
        let output = try String(contentsOf: dir.appendingPathComponent("reviewer-output.txt"), encoding: .utf8)
        #expect(output.hasPrefix("The change does what the task asks."))
        let stored = try f.store.events(runId: "20261007-120000-test").map(\.event)
        #expect(stored.contains(.agentOutput(agentId: "rev", line: "$ swift test", kind: .command)))

        // The terminal shows the formatted lines with their kinds.
        var transcript = RunTranscript()
        for event in stored { transcript.apply(event) }
        let terminal = TerminalContent.lines(of: .agent(agentId: "rev", role: .reviewer), in: transcript, round: 1)
        #expect(terminal.contains(TerminalLine(.command, "$ swift test")))
        #expect(terminal.contains(TerminalLine(.tool, "• Read /tmp/project/Sources/A.swift")), "outside the repo the path stays absolute")
        #expect(terminal.contains { $0.kind == .error })
        #expect(terminal.contains(TerminalLine(.stderr, "fake-stream-json: starting")))
    }

    @Test func reviewLoopFailsWhenTheResultIsAnError() async throws {
        let f = try ReviewLoopFixture()
        let catalog = f.catalog(
            reviewerScript: "fake-stream-json.sh",
            reviewerEnv: ["FAKE_EVENTS": TestSupport.fixture("stream-json/claude-error.jsonl")],
            reviewerOutput: spec
        )
        let events = try await f.run(f.config(), catalog)
        #expect(events.last == .runFinished(.reviewerFailed))
        #expect(events.contains(.agentOutput(
            agentId: "rev", line: "✗ Failed to authenticate. API Error: 401 OAuth token has expired.", kind: .error
        )))
        #expect(try f.store.record(runId: "20261007-120000-test").detail
            == "Reviewer 'rev' reported an error in round 1: Failed to authenticate. API Error: 401 OAuth token has expired.")
    }

    @Test func pathsInsideTheWorkingFolderAreRelative() async throws {
        let f = try ReviewLoopFixture()
        let events = f.scratch.file("events.jsonl")
        let edit = #"{"type":"assistant","message":{"content":[{"type":"tool_use","name":"Edit","input":{"file_path":"\#(f.repo.url.path)/Sources/A.swift"}}]}}"#
        let verdict = #"{"type":"result","is_error":false,"result":"<<<NOTCHESTRA_VERDICT\n{\"approved\": true, \"summary\": \"ok\", \"issues\": []}\nNOTCHESTRA_VERDICT>>>"}"#
        try (edit + "\n" + verdict + "\n").write(to: events, atomically: true, encoding: .utf8)
        let catalog = f.catalog(reviewerScript: "fake-stream-json.sh", reviewerEnv: ["FAKE_EVENTS": events.path], reviewerOutput: spec)
        let run = try await f.run(f.config(), catalog)
        #expect(run.last == .runFinished(.approved))
        #expect(run.contains(.agentOutput(agentId: "rev", line: "✎ Edit Sources/A.swift", kind: .tool)))
    }
}
