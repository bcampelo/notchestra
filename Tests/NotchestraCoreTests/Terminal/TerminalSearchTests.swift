import Foundation
import Testing
@testable import NotchestraCore

@Suite struct TerminalSearchTests {
    @Test func findsEveryMatchIgnoringCaseAndAccents() {
        let ranges = TerminalSearch.ranges(of: "codigo", in: "Saiu com Código 1\ncódigo 2")
        #expect(ranges == [NSRange(location: 9, length: 6), NSRange(location: 18, length: 6)])
        #expect(TerminalSearch.ranges(of: "", in: "abc").isEmpty)
        #expect(TerminalSearch.ranges(of: "aa", in: "aaaa").count == 2)
    }

    @Test func navigatesAndWraps() {
        var search = TerminalSearch(query: "ok")
        search.update(text: "ok\nfail\nok\nok")
        #expect(search.status == "1 de 3")
        search.next()
        search.next()
        #expect(search.status == "3 de 3")
        search.next()
        #expect(search.current == 0)
        search.previous()
        #expect(search.current == 2)
    }

    @Test func statusWithoutResults() {
        var search = TerminalSearch()
        search.update(text: "abc")
        #expect(search.status == "")
        search.query = "zzz"
        search.update(text: "abc")
        #expect(search.status == "Nenhum resultado")
        #expect(search.currentRange == nil)
    }

    @Test func currentMatchSurvivesAppendAndTrim() {
        var search = TerminalSearch(query: "ok")
        search.update(text: "ok\nok\nok")
        search.next()
        #expect(search.currentRange?.location == 3)
        search.update(text: "ok\nok\nok\nok")
        #expect(search.currentRange?.location == 3)
        // First line ("ok\n", 3 characters) trimmed: the same match is now at 0.
        search.update(text: "ok\nok\nok", removedPrefix: 3)
        #expect(search.currentRange?.location == 0)
    }

    @Test func newQueryStartsAtTheFirstMatch() {
        var search = TerminalSearch(query: "ok")
        search.update(text: "ok ok")
        search.next()
        search.query = "o"
        search.update(text: "ok ok")
        #expect(search.current == 0)
    }
}
