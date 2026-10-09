import AppKit
import NotchestraCore
import SwiftTerm

/// The real terminal of one session: a SwiftTerm `LocalProcessTerminalView` running the agent in a
/// pseudo-terminal. Owned by `SessionsModel`, not by SwiftUI, so closing the window keeps the process
/// and the screen. Restarting creates a new terminal view (clean screen) in the same container.
@MainActor
final class SessionTerminal: NSObject {
    /// Hosted by `SessionTerminalView`; the terminal view fills it.
    let container = NSView()
    private(set) var view: InputTerminalView
    /// pid of the current process, 0 before the start.
    private(set) var pid: pid_t = 0
    private(set) var hasExited = true

    var onExit: ((SessionExit) -> Void)?
    var onTitle: ((String) -> Void)?
    /// What the user typed (and pasted) in this launch, to suggest the review task.
    private(set) var typed = TypedInput()

    /// Seconds between SIGTERM and SIGKILL when the session is closed.
    static let killGracePeriod: Duration = .seconds(3)

    override init() {
        view = Self.makeView()
        super.init()
        install(view)
    }

    // MARK: Process

    /// Starts the agent. Returns false when the pseudo-terminal could not be created.
    @discardableResult
    func start(_ launch: SessionLaunch) -> Bool {
        if pid != 0 { replaceView() }
        typed = TypedInput()
        hasExited = false
        view.startProcess(
            executable: launch.executable, args: launch.arguments, environment: launch.environment,
            execName: nil, currentDirectory: launch.workingDirectory
        )
        pid = view.process.shellPid
        guard view.process.running, pid > 0 else {
            hasExited = true
            return false
        }
        return true
    }

    /// Hangs up the whole process group (like closing a Terminal tab), then SIGKILL if it is still
    /// there after the grace period. The exit arrives through `onExit`.
    func stop() {
        guard !hasExited, pid > 0 else { return }
        let pid = pid
        kill(-pid, SIGHUP)
        kill(-pid, SIGTERM)
        Task { [weak self] in
            try? await Task.sleep(for: Self.killGracePeriod)
            guard let self, self.pid == pid, !self.hasExited else { return }
            kill(-pid, SIGKILL)
        }
    }

    /// Kills right away, without waiting (quitting the app).
    func killNow() {
        guard !hasExited, pid > 0 else { return }
        kill(-pid, SIGHUP)
        kill(-pid, SIGKILL)
    }

    // MARK: Input

    /// Writes `text` to the program as if typed. Must run on the main thread (SwiftTerm contract).
    /// Not recorded in `typed`: it was written by the app, not by the user.
    func send(_ text: String) {
        view.recordsInput = false
        view.send(txt: text)
        view.recordsInput = true
    }

    /// The program asked for bracketed paste (`ESC[?2004h`): pasted text is not taken as typed keys.
    var acceptsBracketedPaste: Bool { view.terminal.bracketedPasteMode }

    func focus() {
        view.window?.makeFirstResponder(view)
    }

    /// Debug demo: shows text without a process.
    func feed(_ text: String) {
        view.feed(text: text)
    }

    // MARK: View

    private func replaceView() {
        view.processDelegate = nil
        view.removeFromSuperview()
        view = Self.makeView()
        install(view)
    }

    /// The terminal's background for the window's theme (`#0C0C0E` dark, `#1C1B19` light).
    func setBackground(_ color: NSColor) {
        container.layer?.backgroundColor = color.cgColor
        guard view.nativeBackgroundColor != color else { return }
        view.nativeBackgroundColor = color
    }

    private func install(_ view: InputTerminalView) {
        view.processDelegate = self
        view.onInput = { [weak self] bytes in self?.typed.feed(bytes) }
        view.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(view)
        NSLayoutConstraint.activate([
            view.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 10),
            view.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -4),
            view.topAnchor.constraint(equalTo: container.topAnchor, constant: 8),
            view.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -4),
        ])
        container.wantsLayer = true
        container.layer?.backgroundColor = TerminalStyle.background.cgColor
    }

    private static func makeView() -> InputTerminalView {
        let view = InputTerminalView(frame: CGRect(x: 0, y: 0, width: 800, height: 500))
        view.font = TerminalStyle.sessionFont
        view.nativeBackgroundColor = TerminalStyle.background
        view.nativeForegroundColor = TerminalStyle.text
        view.caretColor = TerminalStyle.caret
        view.selectedTextBackgroundColor = TerminalStyle.selection
        view.selectedTextForegroundColor = TerminalStyle.text
        view.installColors(TerminalStyle.ansiPalette)
        // Like Terminal.app: Option types the characters of the keyboard layout.
        view.optionAsMetaKey = false
        return view
    }
}

/// Terminal view that reports the bytes the user sends to the program (keys and pastes).
final class InputTerminalView: LocalProcessTerminalView {
    var onInput: ((ArraySlice<UInt8>) -> Void)?
    var recordsInput = true

    override func send(source: SwiftTerm.TerminalView, data: ArraySlice<UInt8>) {
        if recordsInput { onInput?(data) }
        super.send(source: source, data: data)
    }
}

extension SessionTerminal: @preconcurrency LocalProcessTerminalViewDelegate {
    func sizeChanged(source: LocalProcessTerminalView, newCols: Int, newRows: Int) {}

    func setTerminalTitle(source: LocalProcessTerminalView, title: String) {
        guard source === view else { return }
        onTitle?(title)
    }

    func hostCurrentDirectoryUpdate(source: SwiftTerm.TerminalView, directory: String?) {}

    /// `exitCode` is the raw `waitpid` status (see docs/decisoes/0004).
    func processTerminated(source: SwiftTerm.TerminalView, exitCode: Int32?) {
        guard source === view, !hasExited else { return }
        hasExited = true
        onExit?(SessionExit(waitStatus: exitCode))
    }
}

extension TerminalStyle {
    /// The 16 ANSI colors, tuned for the dark background (close to Terminal.app's dark profile).
    static let ansiPalette: [SwiftTerm.Color] = [
        0x1C1C1C, 0xE5534B, 0x57AB5A, 0xC69026, 0x539BF5, 0xB083F0, 0x39C5CF, 0xC9D1D9,
        0x6E7681, 0xFF7B72, 0x7EE787, 0xE3B341, 0x79C0FF, 0xD2A8FF, 0x56D4DD, 0xF0F6FC,
    ].map { hex in
        SwiftTerm.Color(red8: UInt16((hex >> 16) & 0xff), green8: UInt16((hex >> 8) & 0xff), blue8: UInt16(hex & 0xff))
    }
}
