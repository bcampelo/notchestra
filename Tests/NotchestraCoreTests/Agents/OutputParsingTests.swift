import Foundation
import Testing
@testable import NotchestraCore

@Suite struct OutputParsingTests {
    @Test func stripsANSISequences() {
        #expect(ANSI.strip("\u{1B}[1;32mok\u{1B}[0m done") == "ok done")
        #expect(ANSI.strip("\u{1B}]0;title\u{07}text") == "text")
        #expect(ANSI.strip("\u{1B}[2K\u{1B}[1Gprogress") == "progress")
        #expect(ANSI.strip("plain") == "plain")
    }

    @Test func cleanLineKeepsTextAfterLastCarriageReturn() {
        #expect(ANSI.cleanLine("10%\r50%\r100%") == "100%")
        #expect(ANSI.cleanLine("windows line\r") == "windows line")
    }

    @Test func extractsTopLevelKey() {
        #expect(JSONTextExtractor.extract(path: "result", from: #"{"result": "hello"}"#) == "hello")
    }

    @Test func extractsNestedPathWithArrayIndex() {
        let json = #"{"data": {"messages": [{"text": "a"}, {"text": "b"}]}}"#
        #expect(JSONTextExtractor.extract(path: "data.messages.1.text", from: json) == "b")
    }

    @Test func findsJSONAfterLogLines() {
        let output = """
        warning: something
        {"result": "final"}
        """
        #expect(JSONTextExtractor.extract(path: "result", from: output) == "final")
    }

    @Test func nonStringValueIsReturnedAsJSON() {
        #expect(JSONTextExtractor.extract(path: "n", from: #"{"n": {"b": 1, "a": 2}}"#) == #"{"a":2,"b":1}"#)
    }

    @Test func missingPathReturnsNil() {
        #expect(JSONTextExtractor.extract(path: "nope", from: #"{"result": "x"}"#) == nil)
        #expect(JSONTextExtractor.extract(path: "result", from: "not json") == nil)
    }

    @Test func jsonSpecFallsBackToCleanTextWhenPathIsMissing() {
        #expect(AgentRunner.extractText(from: "plain answer\n", spec: .json(textPath: "result")) == "plain answer")
    }

    @Test func reportedErrorReadsTheErrorPath() {
        let spec = OutputSpec.json(textPath: "result", errorPath: "is_error")
        #expect(AgentRunner.reportedError(in: #"{"is_error": true, "result": "x"}"#, spec: spec))
        #expect(!AgentRunner.reportedError(in: #"{"is_error": false, "result": "x"}"#, spec: spec))
        #expect(!AgentRunner.reportedError(in: #"{"result": "x"}"#, spec: spec))
        #expect(!AgentRunner.reportedError(in: #"{"is_error": true}"#, spec: .json(textPath: "result")))
        #expect(!AgentRunner.reportedError(in: #"{"is_error": true}"#, spec: .text))
    }

    @Test func failureMessagePrefersJSONTextThenStderrThenStdout() {
        let json = OutputSpec.json(textPath: "result")
        #expect(AgentRunner.failureMessage(stdout: #"{"result": "Login expired"}"#, stderr: "noise", spec: json) == "Login expired")
        #expect(AgentRunner.failureMessage(stdout: "not json", stderr: "warn\nboom\n\n", spec: json) == "boom")
        #expect(AgentRunner.failureMessage(stdout: "a\nlast words\n", stderr: "", spec: .text) == "last words")
        #expect(AgentRunner.failureMessage(stdout: "", stderr: " \n", spec: .text) == nil)
    }

    @Test func failureMessageIsOneShortLine() throws {
        let message = try #require(AgentRunner.failureMessage(
            stdout: #"{"result": "first\n\nsecond   line"}"#, stderr: "", spec: .json(textPath: "result")
        ))
        #expect(message == "first second line")

        let long = String(repeating: "x", count: 1000)
        let truncated = try #require(AgentRunner.failureMessage(stdout: long, stderr: "", spec: .text))
        #expect(truncated.count == AgentRunner.failureMessageLimit)
        #expect(truncated.hasSuffix("…"))
    }

    @Test func decodesOptionalErrorPath() throws {
        let decode = { (json: String) in try JSONDecoder().decode(OutputSpec.self, from: Data(json.utf8)) }
        #expect(try decode(#"{"format": "json", "textPath": "result"}"#) == .json(textPath: "result", errorPath: nil))
        #expect(try decode(#"{"format": "json", "textPath": "r", "errorPath": "is_error"}"#) == .json(textPath: "r", errorPath: "is_error"))
    }
}
