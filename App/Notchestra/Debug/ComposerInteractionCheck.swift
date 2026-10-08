#if DEBUG
import AppKit
import NotchestraCore
import SwiftUI

/// Debug only: `--check-composer` drives the composer of a demo window with synthetic mouse and
/// keyboard events posted to the AppKit event queue (the same path as real input after the window
/// server), then prints one line per step and exits with 1 if any failed. No agent is called: the
/// start is intercepted.
///
/// Controls are found through `CheckAnchors` (the SwiftUI accessibility tree stays empty without an
/// assistive client). Not covered: pop-up menus (their tracking loop blocks) and the contents of the
/// open panel, which runs in another process. The check only confirms that the panel opens.
@MainActor
enum ComposerInteractionCheck {
    private static var failures = 0

    static func run() -> Int32 {
        NSApp.setActivationPolicy(.accessory)
        NSApp.activate(ignoringOtherApps: true)
        let fixture = DemoFixtures.make()
        defer { try? FileManager.default.removeItem(at: fixture.root) }

        checkComposer(fixture: fixture)
        checkFolderPicker(fixture: fixture)
        checkSaveTemplateSheet()

        print(failures == 0 ? "OK: all composer interactions passed" : "FAILED: \(failures) step(s)")
        return failures == 0 ? 0 : 1
    }

    // MARK: Steps

    private static func checkComposer(fixture: DemoFixtures.Fixture) {
        let (model, window) = makeWindow(fixture: fixture)
        defer { window.close() }
        var launched: ReviewLoopConfig?
        model.composer.launchOverride = { launched = $0 }
        // The start checks the folder on disk: the recent projects are real folders under the fixture.
        let home = fixture.root.appendingPathComponent("Projetos").path
        for name in ["notchestra-teste", "site-pessoal"] {
            try? FileManager.default.createDirectory(atPath: "\(home)/\(name)", withIntermediateDirectories: true)
        }
        let recents = ["notchestra-teste", "site-pessoal"].map { RecentProjects.Entry(path: "\(home)/\($0)", lastUsed: Date()) }
        model.composer.recentsProvider = { _ in recents }
        model.composer.prepare(runs: [])
        settle()

        // Mouse: a recent project row.
        click("recent:notchestra-teste", in: window)
        expect("click on a recent project chooses it", model.composer.composer.directory == "\(home)/notchestra-teste")
        expect("⌘↩ is disabled without a task", !model.composer.canStart)

        // Mouse + keyboard: the task editor.
        click("task", in: window)
        type("hello", in: window)
        expect("typing in the task editor fills the task", model.composer.composer.task == "hello")

        // Keyboard: Return in a criterion adds the row below and moves the focus there.
        click("criterion:0", in: window)
        type("ok", in: window)
        press(keyCode: 36, characters: "\r", in: window)
        type("go", in: window)
        expect("Return in a criterion adds a row below", model.composer.composer.criteria == ["ok", "go"])

        // Mouse: "Adicionar critério" and the remove button.
        click("add-criterion", in: window)
        expect("“Adicionar critério” adds an empty row", model.composer.composer.criteria == ["ok", "go", ""])
        click("remove:2", in: window)
        expect("the minus button removes the row", model.composer.composer.criteria == ["ok", "go"])

        // Mouse: the rounds stepper (upper half increments).
        let before = model.composer.composer.maxRounds
        if let frame = anchor("rounds") {
            click(at: CGPoint(x: frame.midX, y: frame.minY + frame.height / 4), in: window)
        }
        expect("the stepper adds a round", model.composer.composer.maxRounds == before + 1)

        // Keyboard: ⌘↩ starts with what was composed.
        press(keyCode: 36, characters: "\r", modifiers: .command, in: window)
        expect(
            "⌘↩ starts the run",
            launched?.task == "hello" && launched?.acceptanceCriteria == ["ok", "go"]
                && launched?.maxRounds == before + 1 && launched?.workingDirectory == NotchestraPaths.resolve("\(home)/notchestra-teste").path
        )

        // A blocked composer ignores ⌘↩.
        launched = nil
        model.composer.runPhaseChanged(.failed("x"))
        model.composer.chooseProject("\(home)/site-pessoal")
        settle()
        press(keyCode: 36, characters: "\r", modifiers: .command, in: window)
        expect("⌘↩ does nothing while the folder is dirty", launched == nil)
    }

    private static func checkFolderPicker(fixture: DemoFixtures.Fixture) {
        let (_, window) = makeWindow(fixture: fixture)
        defer { window.close() }
        let before = Set(NSApp.windows.map(ObjectIdentifier.init))
        click("choose-folder", in: window)
        settle(1.5)
        let panel = NSApp.windows.first { !before.contains(ObjectIdentifier($0)) && $0 is NSOpenPanel }
            ?? window.attachedSheet
        expect("“Escolher pasta…” opens the folder panel", panel != nil)
        if let panel = panel as? NSSavePanel { panel.cancel(nil) } else if let panel { window.endSheet(panel) }
        settle()
    }

    private static func checkSaveTemplateSheet() {
        var saved: (String, Bool)?
        let view = SaveTemplateSheet(suggestedName: "Modelo", hasProject: true, existingNames: []) { saved = ($0, $1) }
        let window = makeWindow(content: view, size: CGSize(width: 440, height: 250))
        defer { window.close() }

        click("template-folder", in: window, leading: true)
        click("template-name", in: window)
        press(keyCode: 0, characters: "a", modifiers: .command, in: window)
        type("bug", in: window)
        press(keyCode: 36, characters: "\r", in: window)
        expect("the template sheet saves the typed name with Return", saved?.0 == "bug" && saved?.1 == true)
    }

    // MARK: Windows

    private static func makeWindow(fixture: DemoFixtures.Fixture) -> (MainWindowModel, NSWindow) {
        let run = RunViewModel(store: fixture.store)
        let model = MainWindowModel(run: run, defaults: nil)
        model.changesProvider = DemoFixtures.changes
        model.diffProvider = DemoDiffs.diff
        DemoComposer.configure(model, root: fixture.root)
        model.composer.composer = RunComposer()
        model.compose()
        let window = makeWindow(content: MainWindow(model: model, managesDock: false), size: CGSize(width: 1280, height: 1240))
        return (model, window)
    }

    private static func makeWindow<V: View>(content: V, size: CGSize) -> NSWindow {
        let window = OffscreenWindow(
            contentRect: CGRect(origin: CGPoint(x: -30000, y: -30000), size: size),
            styleMask: [.titled, .closable, .resizable, .fullSizeContentView], backing: .buffered, defer: false
        )
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: content)
        window.setContentSize(size)
        window.makeKeyAndOrderFront(nil)
        settle(1.2)
        return window
    }

    private final class OffscreenWindow: NSWindow {
        override var canBecomeKey: Bool { true }
        override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
    }

    // MARK: Events

    /// Clicks the middle of the control registered as `id` (or near its leading edge, for a checkbox).
    private static func click(_ id: String, in window: NSWindow, leading: Bool = false) {
        guard let frame = anchor(id) else { return }
        click(at: CGPoint(x: leading ? frame.minX + 8 : frame.midX, y: frame.midY), in: window)
    }

    private static func anchor(_ id: String) -> CGRect? {
        guard let frame = CheckAnchors.frames[id] else {
            print("  control not found: \(id)")
            return nil
        }
        return frame
    }

    /// `point` in the hosting view's coordinates (top-left origin).
    private static func click(at point: CGPoint, in window: NSWindow) {
        guard let host = window.contentView else { return }
        let location = host.convert(point, to: nil)
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            let event = NSEvent.mouseEvent(
                with: type, location: location, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1
            )
            if let event { NSApp.postEvent(event, atStart: false) }
        }
        settle()
    }

    private static let keyCodes: [Character: UInt16] = [
        "a": 0, "s": 1, "d": 2, "f": 3, "h": 4, "g": 5, "z": 6, "x": 7, "c": 8, "v": 9, "b": 11, "q": 12, "w": 13,
        "e": 14, "r": 15, "y": 16, "t": 17, "o": 31, "u": 32, "i": 34, "p": 35, "l": 37, "j": 38, "k": 40, "n": 45, "m": 46,
    ]

    private static func type(_ text: String, in window: NSWindow) {
        for character in text {
            press(keyCode: keyCodes[character] ?? 0, characters: String(character), in: window, settles: false)
        }
        settle()
    }

    private static func press(
        keyCode: UInt16, characters: String, modifiers: NSEvent.ModifierFlags = [], in window: NSWindow, settles: Bool = true
    ) {
        for type in [NSEvent.EventType.keyDown, .keyUp] {
            let event = NSEvent.keyEvent(
                with: type, location: .zero, modifierFlags: modifiers, timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber, context: nil, characters: characters,
                charactersIgnoringModifiers: characters, isARepeat: false, keyCode: keyCode
            )
            if let event { NSApp.postEvent(event, atStart: false) }
        }
        settle(settles ? 0.6 : 0.05)
    }

    /// Runs the app's event loop for `seconds`: dispatches the posted events like `NSApp.run` would.
    private static func settle(_ seconds: TimeInterval = 0.6) {
        let deadline = Date().addingTimeInterval(seconds)
        while Date() < deadline {
            if let event = NSApp.nextEvent(matching: .any, until: deadline, inMode: .default, dequeue: true) {
                NSApp.sendEvent(event)
            }
        }
    }

    private static func expect(_ step: String, _ condition: Bool) {
        print("\(condition ? "PASS" : "FAIL")  \(step)")
        if !condition { failures += 1 }
    }
}
#endif
