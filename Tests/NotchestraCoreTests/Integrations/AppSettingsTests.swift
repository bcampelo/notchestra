import Foundation
import Testing
@testable import NotchestraCore

@Suite struct AppSettingsTests {
    @Test func missingFileGivesDefaults() throws {
        let dir = try TempDir()
        let settings = AppSettings.load(from: dir.file("settings.json"))
        #expect(settings == AppSettings())
        #expect(settings.activeOpenWindowShortcut == .defaultOpenWindow)
    }

    @Test func savesAndLoads() throws {
        let dir = try TempDir()
        let url = dir.file("settings.json")
        let custom = HotKey(keyCode: KeyCode.k, modifiers: [.control, .option])
        try AppSettings(openWindowShortcut: custom, openWindowShortcutEnabled: false).save(to: url)
        let loaded = AppSettings.load(from: url)
        #expect(loaded.openWindowShortcut == custom)
        #expect(!loaded.openWindowShortcutEnabled)
        #expect(loaded.activeOpenWindowShortcut == nil)
    }

    @Test func brokenOrPartialFilesFallBackToDefaults() throws {
        let dir = try TempDir()
        let url = dir.file("settings.json")
        try Data("not json".utf8).write(to: url)
        #expect(AppSettings.load(from: url) == AppSettings())

        try Data(#"{"openWindowShortcutEnabled": false}"#.utf8).write(to: url)
        #expect(AppSettings.load(from: url) == AppSettings(openWindowShortcutEnabled: false))

        // A shortcut edited by hand into something invalid (⌘N) is replaced by the default.
        try Data(#"{"openWindowShortcut": {"key": 45, "modifiers": ["command"]}}"#.utf8).write(to: url)
        #expect(AppSettings.load(from: url).openWindowShortcut == .defaultOpenWindow)
    }
}
