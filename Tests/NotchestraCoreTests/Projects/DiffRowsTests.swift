import Testing
@testable import NotchestraCore

@Suite struct DiffRowsTests {
    private let text = """
    @@ -1,3 +1,3 @@ struct X {
     a
    -b
    +B
    @@ -98,2 +98,3 @@
     y
    +z
     w

    """

    @Test func hunkHeadersThenLines() {
        let rows = DiffRows(FileDiff.parse(text, path: "x")).rows
        #expect(rows.count == 8)
        #expect(rows[0] == .hunk(id: 0, range: "@@ -1,3 +1,3 @@", context: "struct X {"))
        #expect(rows[4] == .hunk(id: 4, range: "@@ -98,2 +98,3 @@", context: ""))
        guard case .line(_, let line) = rows[3] else {
            Issue.record("expected a line")
            return
        }
        #expect(line.kind == .added && line.text == "B")
        #expect(Set(rows.map(\.id)).count == rows.count)
    }

    @Test func numberColumnFitsTheLargestLineNumber() {
        #expect(DiffRows(FileDiff.parse(text, path: "x")).numberDigits == 3)
        #expect(DiffRows(FileDiff.parse("@@ -1 +1 @@\n-a\n+b\n", path: "x")).numberDigits == 2)
    }

    @Test func limitHidesTheRest() {
        let rows = DiffRows(FileDiff.parse(text, path: "x"), limit: 2)
        #expect(rows.rows.count == 3)
        #expect(rows.hiddenLines == 4)
    }

    @Test func emptyAndBinaryDiffsHaveNoRows() {
        #expect(DiffRows(FileDiff(path: "x", isBinary: false, hunks: [])).isEmpty)
        #expect(DiffRows(FileDiff.parse("Binary files a/i.png and b/i.png differ\n", path: "i.png")).isEmpty)
    }

    @Test func splitKeepsHeadersItCannotRead() {
        #expect(DiffRows.split("@@ -1 +1 @@  func main()") == ("@@ -1 +1 @@", "func main()"))
        #expect(DiffRows.split("garbage") == ("garbage", ""))
    }
}
