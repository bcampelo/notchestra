import Foundation
import Testing
@testable import NotchestraCore

@Suite struct FileDiffTests {
    private let sample = """
    diff --git a/Sources/X.swift b/Sources/X.swift
    index 1111111..2222222 100644
    --- a/Sources/X.swift
    +++ b/Sources/X.swift
    @@ -1,4 +1,5 @@ struct X {
     let a = 1
    -let b = 2
    +let b = 3
    +let c = 4
     let d = 5
     let e = 6
    @@ -20 +21 @@
    --- old dashes
    +++ new pluses
    \\ No newline at end of file

    """

    @Test func parsesHunksWithLineNumbers() {
        let diff = FileDiff.parse(sample, path: "Sources/X.swift")
        #expect(diff.hunks.count == 2)
        #expect(diff.hunks[0].header == "@@ -1,4 +1,5 @@ struct X {")
        let lines = diff.hunks[0].lines
        #expect(lines.map(\.kind) == [.context, .removed, .added, .added, .context, .context])
        #expect(lines[0].oldNumber == 1 && lines[0].newNumber == 1)
        #expect(lines[1].text == "let b = 2" && lines[1].oldNumber == 2 && lines[1].newNumber == nil)
        #expect(lines[2].newNumber == 2 && lines[3].newNumber == 3)
        #expect(lines[4].oldNumber == 3 && lines[4].newNumber == 4)
        #expect(diff.additions == 3)
        #expect(diff.deletions == 2)
        #expect(!diff.isBinary)
    }

    @Test func linesThatLookLikeHeadersInsideAHunkAreContent() {
        let hunk = FileDiff.parse(sample, path: "x").hunks[1]
        #expect(hunk.lines.map(\.kind) == [.removed, .added, .note])
        #expect(hunk.lines[0].text == "-- old dashes" && hunk.lines[0].oldNumber == 20)
        #expect(hunk.lines[1].text == "++ new pluses" && hunk.lines[1].newNumber == 21)
    }

    @Test func binaryFiles() {
        let diff = FileDiff.parse("diff --git a/i.png b/i.png\nBinary files a/i.png and b/i.png differ\n", path: "i.png")
        #expect(diff.isBinary)
        #expect(diff.hunks.isEmpty)
    }

    @Test func newFileStartsAtLineOne() {
        let diff = FileDiff.parse("--- /dev/null\n+++ b/n.txt\n@@ -0,0 +1,2 @@\n+a\n+b\n", path: "n.txt")
        #expect(diff.hunks[0].lines.map(\.newNumber) == [1, 2])
    }
}

@Suite struct ChangedFileTests {
    @Test func joinsNumstatAndNameStatus() {
        let numstat = "3\t1\tSources/A.swift\0" + "10\t0\tNew file.txt\0" + "-\t-\tlogo.png\0" + "0\t7\tOld.swift\0"
        let nameStatus = "M\0Sources/A.swift\0A\0New file.txt\0A\0logo.png\0D\0Old.swift\0"
        let files = ChangedFile.parse(numstat: numstat, nameStatus: nameStatus)
        #expect(files == [
            ChangedFile(path: "Sources/A.swift", status: .modified, additions: 3, deletions: 1),
            ChangedFile(path: "New file.txt", status: .added, additions: 10, deletions: 0),
            ChangedFile(path: "logo.png", status: .added, additions: nil, deletions: nil),
            ChangedFile(path: "Old.swift", status: .deleted, additions: 0, deletions: 7),
        ])
        #expect(files[2].isBinary)
    }

    @Test func emptyDiff() {
        #expect(ChangedFile.parse(numstat: "", nameStatus: "").isEmpty)
    }
}
