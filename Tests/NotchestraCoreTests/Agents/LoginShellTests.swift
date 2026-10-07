import Foundation
import Testing
@testable import NotchestraCore

@Suite struct LoginShellTests {
    @Test func extractsPathBetweenMarkers() {
        let output = "Welcome to zsh!\n__NOTCHESTRA_PATH_START__/a:/b__NOTCHESTRA_PATH_END__bye"
        #expect(LoginShell.extractPath(from: output) == "/a:/b")
        #expect(LoginShell.extractPath(from: "no markers") == nil)
    }

    @Test func mergeKeepsFirstOccurrenceOrder() {
        #expect(LoginShell.merge("/a:/b", "/b:/c:", "/a") == "/a:/b:/c")
    }

    @Test func resolvesPathFromShell() async {
        // Uses /bin/sh, not the user's zsh, so the test does not depend on dotfiles.
        let path = await LoginShell.resolve(shell: "/bin/sh", timeout: .seconds(5))
        #expect(path.split(separator: ":").contains("/bin"))
    }
}
