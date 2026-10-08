#if DEBUG
import AppKit
import Carbon.HIToolbox
import NotchestraCore
import SwiftUI

/// Debug only: `--check-integrations` runs inside the real app (real scenes, menu bar icon, notch)
/// and checks the step 8 integrations, then prints one line per step and exits with 1 if any failed:
/// the global shortcut, the Dock icon only while a window is open, the click on the island and the
/// shortcut recorder in Ajustes. The demo run is played (no agent is called) and the shortcut is a
/// test one kept in memory, so the user's settings.json is not touched.
///
/// The shortcut press is delivered as the Carbon hot key event the system sends. Pressing the real
/// keys through the window server needs the Accessibility permission; that step runs only when it was
/// granted to the terminal and is reported as SKIP otherwise.
@MainActor
enum IntegrationCheck {
    /// Unlikely to be taken by another app: ⌃⌥⇧F19.
    static let hotKey = HotKey(keyCode: KeyCode.f19, modifiers: [.control, .option, .shift])
    static let registrar = GlobalHotKey()

    private static var failures = 0

    static func start(app: AppDelegate) {
        Task {
            await run(app: app)
            print(failures == 0 ? "OK: all integration checks passed" : "FAILED: \(failures) step(s)")
            exit(failures == 0 ? 0 : 1)
        }
    }

    private static func run(app: AppDelegate) async {
        await settle(1.5)
        expect("starts as a menu bar app, without a Dock icon", NSApp.activationPolicy() == .accessory)
        expect("the menu bar icon hands openWindow to the opener", app.opener.openWindow != nil)

        await checkShortcut(app: app)
        await checkIsland(app: app)
        await checkSettings(app: app)

        app.viewModel.cancel()
        await settle(0.5)
    }

    // MARK: Steps

    private static func checkShortcut(app: AppDelegate) async {
        expect("the global shortcut \(hotKey.displayString) is registered", app.shortcuts.registrationError == nil)
        let other = GlobalHotKey()
        do {
            try other.register(hotKey)
            expect("a taken combination is reported as in use", false)
            other.unregister()
        } catch {
            expect("a taken combination is reported as in use", error == .inUse)
        }

        sendHotKeyEvent(id: registrar.id)
        await settle(1.5)
        expect("the shortcut opens the main window", app.opener.mainWindow?.isVisible == true)
        expect("the app shows in the Dock while the window is open", NSApp.activationPolicy() == .regular)

        await closeMainWindow(app: app)
        expect("closing the window leaves only the menu bar icon", NSApp.activationPolicy() == .accessory)

        if CGPreflightPostEventAccess() {
            pressRealKeys(hotKey)
            await settle(1.5)
            expect("pressing the real keys opens the window", app.opener.mainWindow?.isVisible == true)
            await closeMainWindow(app: app)
        } else {
            print("SKIP  pressing the real keys (the terminal has no Accessibility permission)")
        }
    }

    /// The main window is opened first and the click has to change what it shows: the window is then
    /// sure to come from the click. Opening a closed window is the same `MainWindowOpener.open` call
    /// checked with the shortcut.
    private static func checkIsland(app: AppDelegate) async {
        let model = app.mainModel
        DemoRun.play(on: app.viewModel, approve: true)
        for _ in 0..<30 where app.viewModel.state.runId == nil { await settle(0.1) }
        app.opener.open()
        // `liveRunStarted` selects the run on its own: wait for it, then leave the run.
        await settle(1.5)
        model.sidebarSelection = .agents
        model.selectedRunId = nil

        let presentation = IslandPresentation()
        presentation.mode = .expanded
        let island = IslandWindow.make(
            IslandExpandedView(viewModel: app.viewModel, presentation: presentation).padding(15),
            size: CGSize(width: 400, height: 220)
        )
        await settle(1)
        // The information part (agent, output, verdict), away from the buttons.
        if let frame = anchor("island-info") {
            await click(at: CGPoint(x: frame.midX, y: frame.midY), in: island, direct: true)
        }
        await settle(1.5)
        expect(
            "clicking the island shows the live run, under “Em andamento”",
            model.selectedRunId == "demo" && model.sidebarSelection == .running && !model.isComposing
                && app.opener.mainWindow?.isVisible == true
        )
        expect("…without cancelling it", app.viewModel.state.isActive && !app.viewModel.state.isCancelling)

        model.sidebarSelection = .agents
        model.selectedRunId = nil
        if let frame = anchor("island-open") {
            await click(at: CGPoint(x: frame.midX, y: frame.midY), in: island, direct: true)
        }
        await settle(1.5)
        expect("“Abrir” on the island does the same", model.selectedRunId == "demo" && model.sidebarSelection == .running)

        // The cancel button inside the island keeps its own action.
        model.sidebarSelection = .agents
        model.selectedRunId = nil
        await settle(0.5)
        if let frame = anchor("island-cancel") {
            await click(at: CGPoint(x: frame.midX, y: frame.midY), in: island, direct: true)
        }
        await settle(1.5)
        print("DEBUG outcome=\(String(describing: app.viewModel.state.outcome)) cancelling=\(app.viewModel.state.isCancelling) sel=\(String(describing: model.selectedRunId)) cancel=\(anchor("island-cancel") ?? .zero)")
        expect(
            "“Cancelar” on the island cancels and does not open the run",
            app.viewModel.state.outcome == .cancelled && model.selectedRunId == nil
        )

        // The result: the click opens the finished run and dismisses the result.
        presentation.mode = .result
        await settle(1)
        if let frame = anchor("island") {
            await click(at: CGPoint(x: frame.midX, y: frame.midY), in: island, direct: true)
        }
        await settle(1.5)
        expect("clicking the result opens the finished run", model.selectedRunId == "demo")
        expect("…and dismisses the result", app.viewModel.resultDismissed)
        island.close()
        await closeMainWindow(app: app)
    }

    private static func checkSettings(app: AppDelegate) async {
        app.opener.showSettings()
        await settle(1.5)
        let window = NSApp.windows.first {
            $0.isVisible && ($0.identifier?.rawValue.contains("Settings") == true || $0.title.contains("Ajustes") || $0.title.contains("Settings"))
        }
        expect("Ajustes opens", window != nil)
        expect("the app shows in the Dock while Ajustes is open", NSApp.activationPolicy() == .regular)
        guard let window else {
            print("  windows: \(NSApp.windows.map { "\($0.className) '\($0.title)' \($0.identifier?.rawValue ?? "-") visible=\($0.isVisible)" })")
            return
        }
        window.makeKeyAndOrderFront(nil)
        await settle(0.3)

        let shortcuts = app.shortcuts
        if let frame = anchor("shortcut-field") { await click(at: CGPoint(x: frame.midX, y: frame.midY), in: window) }
        await settle()
        expect("clicking the shortcut field starts recording", shortcuts.isRecording)

        press(keyCode: KeyCode.k, characters: "k", modifiers: .command, in: window)
        await settle()
        expect("⌘K is refused with a reason and recording goes on", shortcuts.recordingProblem == .tooCommon && shortcuts.isRecording)

        press(keyCode: KeyCode.escape, characters: "\u{1b}", in: window)
        await settle()
        expect("Esc stops recording and keeps the shortcut", !shortcuts.isRecording && shortcuts.shortcut == hotKey)

        if let frame = anchor("shortcut-field") { await click(at: CGPoint(x: frame.midX, y: frame.midY), in: window) }
        await settle()
        let recorded = HotKey(keyCode: KeyCode.f19, modifiers: [.control, .option])
        press(keyCode: KeyCode.f19, characters: "\u{F716}", modifiers: [.control, .option, .function], in: window)
        await settle()
        expect(
            "a valid combination is saved and registered",
            !shortcuts.isRecording && shortcuts.shortcut == recorded && shortcuts.registrationError == nil
        )
        sendHotKeyEvent(id: registrar.id)
        await settle(1.5)
        expect("the new shortcut opens the main window", app.opener.mainWindow?.isVisible == true)
        await closeMainWindow(app: app)

        window.performClose(nil)
        await settle(1)
        expect("closing Ajustes leaves only the menu bar icon", NSApp.activationPolicy() == .accessory)
    }

    // MARK: Helpers

    private static func closeMainWindow(app: AppDelegate) async {
        app.opener.mainWindow?.performClose(nil)
        await settle(1)
    }

    /// The event the system sends to the app when a registered hot key is pressed.
    private static func sendHotKeyEvent(id: UInt32) {
        var event: EventRef?
        CreateEvent(nil, OSType(kEventClassKeyboard), UInt32(kEventHotKeyPressed), 0, EventAttributes(kEventAttributeNone), &event)
        guard let event else { return }
        var hotKeyId = EventHotKeyID(signature: GlobalHotKey.signature, id: id)
        SetEventParameter(
            event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
            MemoryLayout<EventHotKeyID>.size, &hotKeyId
        )
        SendEventToEventTarget(event, GetApplicationEventTarget())
        ReleaseEvent(event)
    }

    /// Real key presses through the window server (needs the Accessibility permission).
    private static func pressRealKeys(_ hotKey: HotKey) {
        var flags: CGEventFlags = []
        if hotKey.modifiers.contains(.control) { flags.insert(.maskControl) }
        if hotKey.modifiers.contains(.option) { flags.insert(.maskAlternate) }
        if hotKey.modifiers.contains(.shift) { flags.insert(.maskShift) }
        if hotKey.modifiers.contains(.command) { flags.insert(.maskCommand) }
        for down in [true, false] {
            let event = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(hotKey.keyCode), keyDown: down)
            event?.flags = flags
            event?.post(tap: .cghidEventTap)
        }
    }

    private static func anchor(_ id: String) -> CGRect? {
        guard let frame = CheckAnchors.frames[id] else {
            print("  control not found: \(id)")
            return nil
        }
        return frame
    }

    /// `point` in the hosting view's coordinates (top-left origin).
    /// `direct` hands the events to the window instead of the app queue (see `IslandWindow`).
    private static func click(at point: CGPoint, in window: NSWindow, direct: Bool = false) async {
        guard let host = window.contentView else { return }
        let location = host.convert(point, to: nil)
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            let event = NSEvent.mouseEvent(
                with: type, location: location, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1
            )
            if let event { direct ? window.sendEvent(event) : NSApp.postEvent(event, atStart: false) }
            await settle(0.08)
        }
        // The release of a click in a window that is not key is only handled when the next event
        // arrives: a no-op event pushes it through.
        if let nudge = NSEvent.otherEvent(
            with: .applicationDefined, location: .zero, modifierFlags: [], timestamp: 0,
            windowNumber: 0, context: nil, subtype: 0, data1: 0, data2: 0
        ) {
            NSApp.postEvent(nudge, atStart: false)
        }
    }

    private static func press(keyCode: UInt16, characters: String, modifiers: NSEvent.ModifierFlags = [], in window: NSWindow) {
        for type in [NSEvent.EventType.keyDown, .keyUp] {
            let event = NSEvent.keyEvent(
                with: type, location: .zero, modifierFlags: modifiers, timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber, context: nil, characters: characters,
                charactersIgnoringModifiers: characters, isARepeat: false, keyCode: keyCode
            )
            if let event { NSApp.postEvent(event, atStart: false) }
        }
    }

    /// Lets the app's own event loop run (posted events, SwiftUI updates, the demo run).
    private static func settle(_ seconds: Double = 0.6) async {
        try? await Task.sleep(for: .seconds(seconds))
    }

    private static func expect(_ step: String, _ condition: Bool) {
        print("\(condition ? "PASS" : "FAIL")  \(step)")
        if !condition { failures += 1 }
    }

    /// Hosts the island views in an ordinary window that is not key, like the island when the user
    /// clicks it. The real island is a non-activating panel of DynamicNotchKit: synthetic clicks never
    /// reach that kind of window (only the window server's do), so the panel itself is not covered.
    private final class IslandWindow: NSWindow {
        override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }

        static func make<V: View>(_ content: V, size: CGSize) -> NSWindow {
            let window = IslandWindow(
                contentRect: CGRect(origin: CGPoint(x: -30000, y: -30000), size: size),
                styleMask: [.titled, .fullSizeContentView], backing: .buffered, defer: false
            )
            window.isReleasedWhenClosed = false
            // The content fills the window instead of resizing it, so anchors and clicks share an origin.
            window.contentView = NSHostingView(rootView: content.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading))
            window.setContentSize(size)
            window.orderFrontRegardless()
            return window
        }
    }
}
#endif
