import Foundation
import Testing
@testable import NotchestraCore

@Suite struct PermissionDenialTests {
    /// Shape of `claude -p --output-format json` (trimmed from a real run).
    private let claudeOutput = #"""
    {"type":"result","is_error":false,"result":"Done.","permission_denials":[
      {"tool_name":"Bash","tool_use_id":"toolu_1","tool_input":{"command":"python3 fizzbuzz.py","description":"Run"}},
      {"tool_name":"Edit","tool_use_id":"toolu_2","tool_input":{"file_path":"/tmp/a.py","old_string":"x"}},
      {"tool_name":"WebFetch","tool_use_id":"toolu_3","tool_input":{"prompt":"p"}}
    ]}
    """#

    @Test func extractsToolAndWhatItTried() {
        let denials = PermissionDenial.extract(path: "permission_denials", from: claudeOutput)
        #expect(denials == [
            PermissionDenial(tool: "Bash", detail: "python3 fizzbuzz.py"),
            PermissionDenial(tool: "Edit", detail: "/tmp/a.py"),
            PermissionDenial(tool: "WebFetch", detail: #"{"prompt":"p"}"#),
        ])
    }

    /// Shape of `agy -p --output-format json` (1.3.1) when headless mode refused tools.
    @Test func readsAgyDeniedActions() {
        let output = #"{"status":"SUCCESS","response":"","denied_actions":[{"action":"command","display_name":"RunCommand"},{"action":"write_file","display_name":"WriteToFile"}]}"#
        #expect(PermissionDenial.extract(path: "denied_actions", from: output) == [
            PermissionDenial(tool: "RunCommand", detail: "command"),
            PermissionDenial(tool: "WriteToFile", detail: "write_file"),
        ])
    }

    @Test func emptyOrMissingListGivesNothing() {
        #expect(PermissionDenial.extract(path: "permission_denials", from: #"{"permission_denials": []}"#).isEmpty)
        #expect(PermissionDenial.extract(path: "permission_denials", from: #"{"result": "x"}"#).isEmpty)
        #expect(PermissionDenial.extract(path: "permission_denials", from: "not json").isEmpty)
    }

    @Test func runnerReadsDenialsOnlyWhenTheSpecSaysWhere() {
        let spec = OutputSpec.json(textPath: "result", errorPath: "is_error", permissionDenialsPath: "permission_denials")
        #expect(AgentRunner.permissionDenials(in: claudeOutput, spec: spec).count == 3)
        #expect(AgentRunner.permissionDenials(in: claudeOutput, spec: .json(textPath: "result")).isEmpty)
        #expect(AgentRunner.permissionDenials(in: claudeOutput, spec: .text).isEmpty)
    }

    @Test func outputSpecDecodesTheOptionalPath() throws {
        let json = #"{"format": "json", "textPath": "result", "permissionDenialsPath": "permission_denials"}"#
        let spec = try JSONDecoder().decode(OutputSpec.self, from: Data(json.utf8))
        #expect(spec == .json(textPath: "result", permissionDenialsPath: "permission_denials"))
        let encoded = String(decoding: try JSONEncoder().encode(spec), as: UTF8.self)
        #expect(encoded.contains("permissionDenialsPath"))
    }

    @Test func emptyPathIsAConfigProblem() {
        let catalog = AgentCatalog(agents: [AgentDefinition(
            id: "c", name: "C", executable: "c", arguments: ["{prompt}"],
            output: .json(textPath: "result", permissionDenialsPath: ""), timeoutSeconds: 5
        )])
        #expect(catalog.validate() == ["Agent 'c': output.permissionDenialsPath is empty."])
    }
}
