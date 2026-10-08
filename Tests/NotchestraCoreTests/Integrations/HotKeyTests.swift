import Foundation
import Testing
@testable import NotchestraCore

@Suite struct HotKeyTests {
    @Test func defaultIsOptionCommandN() {
        let key = HotKey.defaultOpenWindow
        #expect(key.displayString == "⌥⌘N")
        #expect(key.problem == nil)
        // optionKey (2048) | cmdKey (256)
        #expect(key.carbonModifiers == 2048 + 256)
    }

    @Test func displayFollowsAppleModifierOrder() {
        let key = HotKey(keyCode: KeyCode.k, modifiers: [.command, .shift, .option, .control])
        #expect(key.displayString == "⌃⌥⇧⌘K")
        #expect(key.carbonModifiers == 4096 + 2048 + 512 + 256)
        #expect(HotKey(keyCode: KeyCode.space, modifiers: [.control, .option]).displayString == "⌃⌥Espaço")
        #expect(HotKey(keyCode: KeyCode.f1, modifiers: []).displayString == "F1")
    }

    @Test func plainKeysNeedAModifier() {
        #expect(HotKey(keyCode: KeyCode.n, modifiers: []).problem == .needsModifier)
        #expect(HotKey(keyCode: KeyCode.n, modifiers: [.shift]).problem == .needsModifier)
        // Function keys do not get in the way of typing.
        #expect(HotKey(keyCode: KeyCode.f19, modifiers: []).problem == nil)
        #expect(HotKey(keyCode: KeyCode.f19, modifiers: [.command]).problem == nil)
    }

    @Test func commandAloneIsTooCommon() {
        #expect(HotKey(keyCode: KeyCode.n, modifiers: [.command]).problem == .tooCommon)
        #expect(HotKey(keyCode: KeyCode.n, modifiers: [.command, .shift]).problem == .tooCommon)
        #expect(HotKey(keyCode: KeyCode.space, modifiers: [.command]).problem == .tooCommon)
        #expect(HotKey(keyCode: KeyCode.n, modifiers: [.control]).problem == nil)
        #expect(HotKey(keyCode: KeyCode.n, modifiers: [.control, .shift, .command]).problem == nil)
    }

    @Test func systemShortcutsAreReserved() {
        #expect(HotKey(keyCode: KeyCode.escape, modifiers: [.option, .command]).problem == .reserved)
        #expect(HotKey(keyCode: KeyCode.q, modifiers: [.control, .command]).problem == .reserved)
        #expect(HotKey(keyCode: KeyCode.space, modifiers: [.control]).problem == .reserved)
        #expect(HotKey(keyCode: KeyCode.leftArrow, modifiers: [.control]).problem == .reserved)
        #expect(HotKey(keyCode: KeyCode.leftArrow, modifiers: [.control, .option]).problem == nil)
    }

    @Test func modifierKeysAloneAreNotShortcuts() {
        #expect(HotKey(keyCode: KeyCode.command, modifiers: [.command]).problem == .unsupportedKey)
        #expect(HotKey(keyCode: 0xFF, modifiers: [.option, .command]).problem == .unsupportedKey)
        #expect(HotKey(keyCode: 0xFF, modifiers: [.option]).displayString == "⌥?")
    }

    @Test func recordingInterpretsKeyPresses() {
        #expect(HotKey.record(keyCode: KeyCode.escape, modifiers: []) == .cancel)
        #expect(HotKey.record(keyCode: KeyCode.k, modifiers: [.control, .option]) == .accept(HotKey(keyCode: KeyCode.k, modifiers: [.control, .option])))
        #expect(HotKey.record(keyCode: KeyCode.k, modifiers: [.command]) == .reject(.tooCommon))
        #expect(HotKey.record(keyCode: KeyCode.escape, modifiers: [.option, .command]) == .reject(.reserved))
    }

    @Test func everyProblemHasAMessage() {
        for problem in [HotKey.Problem.unsupportedKey, .needsModifier, .tooCommon, .reserved] {
            #expect(!problem.message.isEmpty)
        }
    }

    @Test func codesWithReadableModifiers() throws {
        let data = try JSONFiles.encoder().encode(HotKey.defaultOpenWindow)
        let json = String(decoding: data, as: UTF8.self)
        #expect(json.contains("\"option\""))
        #expect(json.contains("\"command\""))
        #expect(json.contains("\"key\" : 45"))
        #expect(try JSONFiles.decoder().decode(HotKey.self, from: data) == .defaultOpenWindow)
    }

    @Test func unknownModifierFailsToDecode() {
        let json = Data(#"{"key": 45, "modifiers": ["hyper"]}"#.utf8)
        #expect(throws: DecodingError.self) { try JSONFiles.decoder().decode(HotKey.self, from: json) }
    }
}
