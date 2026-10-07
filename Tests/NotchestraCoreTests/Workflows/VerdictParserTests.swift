import Testing
@testable import NotchestraCore

@Suite struct VerdictParserTests {
    @Test func parsesValidBlock() throws {
        let text = """
        I checked everything.
        <<<NOTCHESTRA_VERDICT
        {
          "approved": false,
          "summary": "Faltou tratar o caso de lista vazia.",
          "issues": [
            { "severity": "high", "description": "Crash com lista vazia", "file": "Sources/X.swift" },
            { "severity": "low", "description": "Typo" }
          ]
        }
        NOTCHESTRA_VERDICT>>>
        """
        let verdict = try VerdictParser.parse(text)
        #expect(verdict.approved == false)
        #expect(verdict.summary == "Faltou tratar o caso de lista vazia.")
        #expect(verdict.issues == [
            .init(severity: .high, description: "Crash com lista vazia", file: "Sources/X.swift"),
            .init(severity: .low, description: "Typo", file: nil),
        ])
    }

    @Test func picksLastOfSeveralBlocks() throws {
        let text = """
        The format is:
        <<<NOTCHESTRA_VERDICT
        {"approved": false, "summary": "first", "issues": []}
        NOTCHESTRA_VERDICT>>>
        Final answer:
        <<<NOTCHESTRA_VERDICT
        {"approved": true, "summary": "second", "issues": []}
        NOTCHESTRA_VERDICT>>>
        trailing text
        """
        let verdict = try VerdictParser.parse(text)
        #expect(verdict == Verdict(approved: true, summary: "second", issues: []))
    }

    @Test func ignoresTrailingUnclosedBlock() throws {
        let text = """
        <<<NOTCHESTRA_VERDICT
        {"approved": true, "summary": "ok", "issues": []}
        NOTCHESTRA_VERDICT>>>
        <<<NOTCHESTRA_VERDICT
        {"approved": false
        """
        #expect(try VerdictParser.parse(text).summary == "ok")
    }

    @Test func brokenJSONThrows() {
        let text = """
        <<<NOTCHESTRA_VERDICT
        {"approved": true, "summary": "missing brace"
        NOTCHESTRA_VERDICT>>>
        """
        #expect {
            try VerdictParser.parse(text)
        } throws: { error in
            if case .invalidJSON = error as? VerdictParser.ParseError { return true }
            return false
        }
    }

    @Test func unknownSeverityThrows() {
        let text = """
        <<<NOTCHESTRA_VERDICT
        {"approved": false, "summary": "x", "issues": [{"severity": "critical", "description": "y"}]}
        NOTCHESTRA_VERDICT>>>
        """
        #expect(throws: VerdictParser.ParseError.self) { try VerdictParser.parse(text) }
    }

    @Test(arguments: [
        "",
        "Looks fine to me.",
        "<<<NOTCHESTRA_VERDICT {\"approved\": true}",
        "NOTCHESTRA_VERDICT>>> only the close marker",
    ])
    func missingBlockThrows(text: String) {
        #expect(throws: VerdictParser.ParseError.noBlock) { try VerdictParser.parse(text) }
    }
}
