import Foundation
import Testing
@testable import NotchestraCore

@Suite struct AgentDraftTests {
    private let claude = AgentDefinition(
        id: "claude", name: "Claude Code", executable: "claude",
        arguments: ["-p", "{prompt}", "--output-format", "json"],
        output: .json(textPath: "result", errorPath: "is_error", permissionDenialsPath: "permission_denials"),
        timeoutSeconds: 900, environment: ["B": "2", "A": "1=x"]
    )

    @Test func roundTripsAnAgentUnchanged() {
        let draft = AgentDraft(claude)
        #expect(draft.argumentsText == "-p\n{prompt}\n--output-format\njson")
        #expect(draft.environmentText == "A=1=x\nB=2")
        #expect(draft.timeoutText == "900")
        #expect(draft.outputFormat == .json)
        #expect(draft.problems.isEmpty)
        #expect(draft.makeDefinition() == claude)
        #expect(!draft.isModified(from: claude))
    }

    @Test func trimsFieldsAndDropsBlankLines() {
        var draft = AgentDraft(claude)
        draft.name = "  Claude  "
        draft.argumentsText = "  -p \n\n{prompt}\n   \n"
        draft.environmentText = "\n KEY = value \n"
        draft.timeoutText = " 60 "
        let agent = draft.makeDefinition()
        #expect(agent?.name == "Claude")
        #expect(agent?.arguments == ["-p", "{prompt}"])
        #expect(agent?.environment == ["KEY": "value"])
        #expect(agent?.timeoutSeconds == 60)
        #expect(draft.isModified(from: claude))
        #expect(draft.commandLine == "claude -p {prompt}")
    }

    @Test func emptyEnvironmentAndOptionalPathsBecomeNil() {
        var draft = AgentDraft(claude)
        draft.environmentText = "  \n"
        draft.errorPath = " "
        draft.permissionDenialsPath = ""
        let agent = draft.makeDefinition()
        #expect(agent?.environment == nil)
        #expect(agent?.output == .json(textPath: "result", errorPath: nil, permissionDenialsPath: nil))
    }

    @Test func switchingToTextIgnoresJSONPaths() {
        var draft = AgentDraft(claude)
        draft.outputFormat = .text
        draft.textPath = ""
        #expect(draft.problems.isEmpty)
        #expect(draft.makeDefinition()?.output == .text)
    }

    @Test func reportsEveryProblemWithItsField() {
        var draft = AgentDraft(claude)
        draft.name = " "
        draft.executable = ""
        draft.argumentsText = "-p\nprompt"
        draft.timeoutText = "0"
        draft.environmentText = "OK=1\nno separator\n1BAD=x\nOK=2"
        draft.textPath = ""
        draft.errorPath = "a..b"
        draft.permissionDenialsPath = "has space"
        #expect(draft.problems == [
            .emptyName, .emptyExecutable, .missingPromptPlaceholder, .invalidTimeout,
            .invalidEnvironmentLine(line: 2), .invalidEnvironmentKey("1BAD"), .duplicatedEnvironmentKey("OK"),
            .emptyTextPath, .invalidPath(.errorPath), .invalidPath(.permissionDenialsPath),
        ])
        #expect(draft.problems(for: .environment).count == 3)
        #expect(draft.problems(for: .arguments) == [.missingPromptPlaceholder])
        #expect(draft.makeDefinition() == nil)
        #expect(draft.isModified(from: claude))
    }

    @Test func timeoutMustBeAPositiveNumber() {
        var draft = AgentDraft(claude)
        for text in ["", "abc", "-5", "1.5"] {
            draft.timeoutText = text
            #expect(draft.problems == [.invalidTimeout], "\(text)")
        }
    }

    @Test func placeholderCanBePartOfAnArgument() {
        var draft = AgentDraft(claude)
        draft.argumentsText = "--prompt={prompt}"
        #expect(draft.problems.isEmpty)
    }

    @Test func validatesPathSyntax() {
        #expect(AgentDraft.isValidPath("result"))
        #expect(AgentDraft.isValidPath("data.items.0.text"))
        #expect(!AgentDraft.isValidPath(".result"))
        #expect(!AgentDraft.isValidPath("result."))
        #expect(!AgentDraft.isValidPath("a b"))
    }

    @Test func validatesEnvironmentKeys() {
        #expect(AgentDraft.isValidEnvironmentKey("_PATH2"))
        #expect(AgentDraft.isValidEnvironmentKey("no_color"))
        #expect(!AgentDraft.isValidEnvironmentKey(""))
        #expect(!AgentDraft.isValidEnvironmentKey("2X"))
        #expect(!AgentDraft.isValidEnvironmentKey("A-B"))
        #expect(!AgentDraft.isValidEnvironmentKey("Á"))
    }

    @Test func colorIsOptionalAndValidated() {
        var draft = AgentDraft(claude)
        #expect(draft.colorText.isEmpty)
        #expect(draft.color == nil)
        #expect(draft.channel == .claude)

        draft.colorText = " #12ab9f "
        #expect(draft.problems.isEmpty)
        #expect(draft.makeDefinition()?.color == "#12ab9f")
        #expect(draft.channel.hex == 0x12AB9F)
        #expect(draft.isModified(from: claude))

        draft.colorText = "laranja"
        #expect(draft.problems == [.invalidColor])
        #expect(draft.problems(for: .color) == [.invalidColor])
        #expect(draft.channel == .claude)

        draft.colorText = ""
        #expect(draft.makeDefinition() == claude)
    }

    @Test func savedColorRoundTripsUnchanged() {
        let colored = AgentDefinition(
            id: "claude", name: "Claude Code", executable: "claude", arguments: ["-p", "{prompt}"],
            timeoutSeconds: 60, color: "#e8795a"
        )
        let draft = AgentDraft(colored)
        #expect(draft.colorText == "#e8795a")
        #expect(!draft.isModified(from: colored))
        #expect(draft.makeDefinition()?.color == "#e8795a")
    }
}
