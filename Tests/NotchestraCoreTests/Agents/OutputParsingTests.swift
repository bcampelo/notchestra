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
}
