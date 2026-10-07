import Testing
@testable import NotchestraCore

@Test func versionIsDefined() {
    #expect(!Notchestra.version.isEmpty)
}
