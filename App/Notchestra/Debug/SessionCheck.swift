#if DEBUG
import AppKit
import NotchestraCore
import SwiftTerm
import SwiftUI

/// Debug only: `--check-sessions <repo>` opens real terminal sessions with the fake interactive agent
/// (`Tests/Fixtures/fake-interactive.sh`, no AI is called) inside an off-screen main window, drives
/// them with synthetic keyboard events and the session actions, and prints one line per step. Exits
/// with 1 if any step failed.
@MainActor
enum SessionCheck {
    private static var failures = 0

    static func run(repo: URL) -> Int32 {
        NSApp.setActivationPolicy(.accessory)
        NSApp.activate(ignoringOtherApps: true)
        let fixture = DemoFixtures.make()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let project = fixture.root.appendingPathComponent("projeto", isDirectory: true)
        try? FileManager.default.createDirectory(at: project, withIntermediateDirectories: true)
        let projectPath = NotchestraPaths.resolve(project.path).path

        let script = repo.appendingPathComponent("Tests/Fixtures/fake-interactive.sh").path
        let reviewerScript = repo.appendingPathComponent("Tests/Fixtures/fake-reviewer.sh").path
        let reviewerState = fixture.root.appendingPathComponent("reviewer-state").path
        let catalog = AgentCatalog(agents: [
            AgentDefinition(id: "rev", name: "Fake reviewer", executable: reviewerScript, arguments: ["{prompt}"], timeoutSeconds: 20,
                            environment: ["FAKE_STATE_FILE": reviewerState, "FAKE_APPROVE_AT": "2"]),
            AgentDefinition(id: "fake", name: "Fake", executable: script, arguments: ["{prompt}"], timeoutSeconds: 10,
                            interactiveArguments: ["--hello", "two words"]),
            AgentDefinition(id: "gone", name: "Gone", executable: "notchestra-missing-cli", arguments: ["{prompt}"], timeoutSeconds: 10),
        ])
        let run = RunViewModel(store: fixture.store)
        run.setCatalog(catalog)
        let model = MainWindowModel(run: run, defaults: nil)
        let sessions = model.sessions
        sessions.reloadAgents = {}
        sessions.recentsProvider = { [RecentProjects.Entry(path: projectPath, lastUsed: Date())] }
        sessions.recordRecent = { _ in }
        sessions.searchPathProvider = { "/usr/bin:/bin:/usr/sbin:/sbin" }
        sessions.availabilityProvider = { catalog in
            AgentAvailability.check(catalog, searchPath: "/usr/bin:/bin")
        }
        let path = "/usr/bin:/bin:/usr/sbin:/sbin"
        let runner = AgentRunner(path: { path })
        let reviews = RunStore(root: fixture.root.appendingPathComponent("reviews"))
        sessions.configureReview = { review in
            review.folderProvider = { await SessionReviewModel.readFolder($0, runner: runner) }
            review.availabilityProvider = { AgentAvailability.check($0, searchPath: path) }
            review.contextProvider = { RunContext(agents: $0, runner: runner, store: reviews) }
        }
        shell("git init -q -b main && git config user.name Test && git config user.email t@example.com"
            + " && echo hi > README.md && git add -A && git commit -q -m init", in: projectPath)

        // New session form, keyboard: ⌘↩ opens it.
        model.sidebarSelection = .newSession
        var window = makeWindow(model)
        sessions.draft = NewSessionDraft(agentId: "fake", directory: projectPath)
        settle(1)
        press(keyCode: 36, characters: "\r", modifiers: .command, in: window)
        guard case .session(let id) = model.sidebarSelection, let terminal = sessions.terminals[id] else {
            expect("⌘↩ in “Nova sessão” opens the session and selects it", false)
            return finish()
        }
        expect("⌘↩ in “Nova sessão” opens the session and selects it", true)
        expect("the session shows up in the sidebar list", sessions.sessions.map(\.id) == [id])

        _ = waitUntil { text(terminal).contains("args=") }
        expect("the agent runs in a real pseudo-terminal", text(terminal).contains("tty: yes"))
        expect("TERM is xterm-256color and NO_COLOR is not set", text(terminal).contains("TERM=xterm-256color") && text(terminal).contains("NO_COLOR=unset"))
        // Long paths wrap at the terminal width: compare without the line breaks.
        let flat = text(terminal).replacingOccurrences(of: "\n", with: "")
        expect("it starts in the chosen folder", flat.contains("pwd=\(projectPath)") || flat.contains("pwd=/private\(projectPath)"))
        if !flat.contains(projectPath) { print("  screen: \(text(terminal))") }
        expect("interactiveArguments are passed as argv", text(terminal).contains("args=--hello two words"))
        expect("the session is running", sessions.session(id)?.status == .running)

        // Keyboard into the terminal.
        settle(0.5)
        expect("the terminal has the keyboard focus", window.firstResponder === terminal.view)
        type("hello", in: window)
        press(keyCode: 36, characters: "\r", in: window)
        expect("typed keys reach the agent", waitUntil { text(terminal).contains("got: hello") })

        // Closing the window keeps the process.
        window.close()
        settle(0.5)
        terminal.send("still here\r")
        expect("closing the window keeps the session running", waitUntil { text(terminal).contains("got: still here") }
            && sessions.session(id)?.isRunning == true && kill(terminal.pid, 0) == 0)
        window = makeWindow(model)
        expect("reopening the window shows the same terminal", terminal.container.window === window && text(terminal).contains("got: hello"))

        // Mandar para revisão: the panel with the changes, the typed task, and the reviewer run once.
        type("add a greeting file", in: window)
        press(keyCode: 36, characters: "\r", in: window)
        shell("echo hello > greeting.txt", in: projectPath)
        click("review-toggle", in: window)
        let review = sessions.reviews[id]
        expect("“Mandar para revisão” opens the panel", review != nil && sessions.isReviewPanelOpen(id))
        // "hello" (one word) and the text the app sent ("still here") are not requests.
        expect("the task comes from what was typed in the session", review?.draft.task == "add a greeting file")
        if review?.draft.task != "add a greeting file" { print("  task: \(review?.draft.task ?? "-")") }
        expect("the panel lists the uncommitted files with +/-", waitUntil {
            review?.folder?.changes.map(\.path) == ["greeting.txt"] && review?.folder?.changes.first?.additions == 1
        })
        expect("the reviewer defaults to an agent other than the session's", review?.draft.reviewer == "rev")
        _ = waitUntil { review?.availability["rev"] != nil }
        click("review-start", in: window)
        expect("“Revisar” runs only the reviewer, once, and shows the verdict", waitUntil {
            review?.phase == .done && review?.verdict?.approved == false
        } && (try? String(contentsOfFile: reviewerState, encoding: .utf8))?.hasPrefix("1") == true)
        expect("the review leaves the folder as it was", shell("git status --porcelain", in: projectPath) == "?? greeting.txt")
        // Colar no terminal: the summary and issues are written, without Enter.
        let before = text(terminal)
        click("review-paste", in: window)
        settle(0.5)
        let afterPaste = text(terminal)
        expect("“Colar no terminal” writes the feedback in one line (no bracketed paste)",
               afterPaste.replacingOccurrences(of: "\n", with: "").contains("A reviewer rejected the changes. Summary: Attempt 1 is incomplete."))
        expect("…and does not press Enter", !afterPaste.contains("got: A reviewer") && afterPaste.components(separatedBy: "got:").count == before.components(separatedBy: "got:").count)
        expect("…and the terminal gets the keyboard back", window.firstResponder === terminal.view && review?.pasted == true)
        expect("pasted text is not taken as typed by the user", terminal.typed.submitted.allSatisfy { !$0.contains("reviewer rejected") })
        press(keyCode: 36, characters: "\r", in: window)
        expect("Enter sends the pasted feedback to the agent", waitUntil { text(terminal).contains("got: A reviewer rejected the changes.") })
        // With bracketed paste on (claude, kiro-cli), the feedback goes as one multi-line paste.
        terminal.send("paste-on\r")
        _ = waitUntil { text(terminal).contains("paste: on") }
        expect("the agent turned bracketed paste on", terminal.acceptsBracketedPaste)
        sessions.pasteFeedback(id)
        settle(0.5)
        expect("with bracketed paste the feedback is not submitted either", !text(terminal).contains("pasted:"))
        press(keyCode: 36, characters: "\r", in: window)
        let sent = waitUntil { text(terminal).replacingOccurrences(of: "\n", with: "").contains("pasted: A reviewer rejected the changes. | Summary: Attempt 1 is incomplete. | Issues to fix:") }
        expect("…and Enter sends it as one paste", sent)
        if !sent { print("  screen: \(text(terminal).suffix(600))") }
        click("review-again", in: window)
        review?.draft.scopeKind = .commits
        shell("git add -A && git commit -q -m greeting", in: projectPath)
        review?.refresh()
        expect("“Commits desde…” picks the commit before the newest as base", waitUntil {
            review?.commitsAfterBase.map(\.subject) == ["greeting"]
        })
        click("review-start", in: window)
        expect("reviewing commits since the base shows the new verdict", waitUntil { review?.phase == .done && review?.verdict?.approved == true })
        click("review-toggle", in: window)
        expect("the button closes the panel again", !sessions.isReviewPanelOpen(id))

        // The agent exits with a code.
        let firstPid = terminal.pid
        terminal.send("exit 3\r")
        expect("an exit shows the exit code", waitUntil { sessions.session(id)?.status == .exited(.exited(code: 3)) })

        expect("quitting now would not ask (nothing running)", SessionQuitPolicy.decide(sessions.list) == .quit)
        // Reiniciar after the exit, from the banner under the terminal.
        click("session-restart", in: window)
        expect("Reiniciar starts the agent again", waitUntil { sessions.session(id)?.isRunning == true && text(terminal).contains("args=") })
        expect("…in a new process, with a clean screen", terminal.pid != firstPid && !text(terminal).contains("got: hello")
            && sessions.session(id)?.launchCount == 2)

        if case .ask(let title, _) = SessionQuitPolicy.decide(sessions.list) {
            expect("quitting with a running session asks first", title == "Encerrar a sessão aberta?")
        } else {
            expect("quitting with a running session asks first", false)
        }
        // Reiniciar while running.
        let secondPid = terminal.pid
        sessions.restart(id)
        expect("Reiniciar while running replaces the process", waitUntil { sessions.session(id)?.isRunning == true && terminal.pid != secondPid }
            && kill(secondPid, 0) != 0)

        // Encerrar.
        let thirdPid = terminal.pid
        sessions.stop(id)
        expect("Encerrar ends the process and the session", waitUntil { sessions.session(id)?.status == .stopped } && kill(thirdPid, 0) != 0)

        // Quit confirmed: every process is killed at once.
        sessions.restart(id)
        _ = waitUntil { sessions.session(id)?.isRunning == true }
        let fourthPid = terminal.pid
        sessions.killAll()
        expect("quitting kills the running agents", waitUntil { kill(fourthPid, 0) != 0 && sessions.session(id)?.isAlive == false })

        // An agent that is not installed.
        model.sidebarSelection = .newSession
        sessions.draft = NewSessionDraft(agentId: "gone", directory: projectPath)
        settle(1)
        expect("an agent missing from the PATH blocks “Abrir sessão”", !sessions.canOpen)

        // Closing a session.
        model.sidebarSelection = .session(id)
        model.closeSession(id)
        expect("closing the session removes it from the sidebar", sessions.sessions.isEmpty && model.sidebarSelection == .newSession)

        window.close()
        return finish()
    }

    @discardableResult
    private static func shell(_ command: String, in directory: String) -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", command]
        process.currentDirectoryURL = URL(fileURLWithPath: directory)
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        try? process.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func click(_ id: String, in window: NSWindow) {
        settle(0.3)
        guard let frame = CheckAnchors.frames[id], let host = window.contentView else {
            print("  control not found: \(id)")
            return
        }
        let location = host.convert(CGPoint(x: frame.midX, y: frame.midY), to: nil)
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            let event = NSEvent.mouseEvent(
                with: type, location: location, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1
            )
            if let event { NSApp.postEvent(event, atStart: false) }
            settle(0.1)
        }
        settle()
    }

    private static func finish() -> Int32 {
        print(failures == 0 ? "OK: all session checks passed" : "FAILED: \(failures) step(s)")
        return failures == 0 ? 0 : 1
    }

    /// Screen text of the terminal, without line breaks: with the review panel open the terminal is
    /// narrow and the agent's lines wrap.
    static func text(_ terminal: SessionTerminal) -> String {
        (String(data: terminal.view.terminal.getBufferAsData(), encoding: .utf8) ?? "")
            .replacingOccurrences(of: "\n", with: "")
    }

    // MARK: Window and events

    private static func makeWindow(_ model: MainWindowModel) -> NSWindow {
        let window = OffscreenWindow(
            contentRect: CGRect(origin: CGPoint(x: -30000, y: -30000), size: CGSize(width: 1280, height: 800)),
            styleMask: [.titled, .closable, .resizable, .fullSizeContentView], backing: .buffered, defer: false
        )
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: MainWindow(model: model, managesDock: false))
        window.makeKeyAndOrderFront(nil)
        settle(1.2)
        return window
    }

    private final class OffscreenWindow: NSWindow {
        override var canBecomeKey: Bool { true }
        override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
    }

    private static let keyCodes: [Character: UInt16] = [
        "a": 0, "s": 1, "d": 2, "f": 3, "h": 4, "g": 5, " ": 49, "z": 6, "x": 7, "c": 8, "v": 9, "b": 11, "q": 12, "w": 13,
        "e": 14, "r": 15, "y": 16, "t": 17, "o": 31, "u": 32, "i": 34, "p": 35, "l": 37, "j": 38, "k": 40, "n": 45, "m": 46,
    ]

    private static func type(_ text: String, in window: NSWindow) {
        for character in text {
            press(keyCode: keyCodes[character] ?? 0, characters: String(character), in: window, settles: false)
        }
        settle(0.3)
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

    private static func settle(_ seconds: TimeInterval = 0.6) {
        let deadline = Date().addingTimeInterval(seconds)
        while Date() < deadline {
            if let event = NSApp.nextEvent(matching: .any, until: deadline, inMode: .default, dequeue: true) {
                NSApp.sendEvent(event)
            }
        }
    }

    /// Runs the event loop until `condition` holds (or 8 s pass).
    @discardableResult
    private static func waitUntil(_ timeout: TimeInterval = 8, _ condition: () -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if condition() { return true }
            settle(0.1)
        }
        return condition()
    }

    private static func expect(_ step: String, _ condition: Bool) {
        print("\(condition ? "PASS" : "FAIL")  \(step)")
        if !condition { failures += 1 }
    }
}
#endif
