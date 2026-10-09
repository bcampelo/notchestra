import AppKit
import NotchestraCore
import Observation

/// The global shortcut that opens the main window: what is saved in settings.json, what is registered
/// with the system and the recorder in Ajustes. Validation and recording decisions are `HotKey`'s.
@MainActor
@Observable
final class ShortcutSettingsModel {
    private(set) var settings: AppSettings
    private(set) var isRecording = false
    /// Why the last key pressed while recording was not taken.
    private(set) var recordingProblem: HotKey.Problem?
    /// The saved shortcut could not be registered (taken by another app, for example).
    private(set) var registrationError: String?

    @ObservationIgnored private let registrar: HotKeyRegistering
    /// nil keeps the settings in memory (snapshots and the debug check).
    @ObservationIgnored private let url: URL?
    @ObservationIgnored private var monitor: Any?

    init(registrar: HotKeyRegistering, url: URL? = AppSettings.defaultURL, settings: AppSettings? = nil) {
        self.registrar = registrar
        self.url = url
        self.settings = settings ?? url.map { AppSettings.load(from: $0) } ?? AppSettings()
    }

    /// What the shortcut does when pressed.
    var onPress: (() -> Void)? {
        get { registrar.onPress }
        set { registrar.onPress = newValue }
    }

    var shortcut: HotKey { settings.openWindowShortcut }
    var isEnabled: Bool { settings.openWindowShortcutEnabled }
    var isDefault: Bool { settings.openWindowShortcut == .defaultOpenWindow }

    /// Registers the saved shortcut (at launch).
    func activate() {
        apply()
    }

    func setEnabled(_ enabled: Bool) {
        guard enabled != settings.openWindowShortcutEnabled else { return }
        if !enabled { stopRecording() }
        settings.openWindowShortcutEnabled = enabled
        save()
        apply()
    }

    func restoreDefault() {
        stopRecording()
        settings.openWindowShortcut = .defaultOpenWindow
        settings.openWindowShortcutEnabled = true
        save()
        apply()
    }

    // MARK: Recording

    /// Listens to the next key presses of this app. The current shortcut is released meanwhile, so
    /// pressing it again records it instead of opening the window.
    func startRecording() {
        guard !isRecording else { return }
        registrar.unregister()
        isRecording = true
        recordingProblem = nil
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            let keyCode = event.keyCode
            let modifiers = HotKey.Modifiers(event.modifierFlags)
            MainActor.assumeIsolated { self?.record(keyCode: keyCode, modifiers: modifiers) }
            return nil
        }
    }

    /// Stops without changing the shortcut.
    func cancelRecording() {
        guard isRecording else { return }
        stopRecording()
        apply()
    }

    func record(keyCode: UInt16, modifiers: HotKey.Modifiers) {
        guard isRecording else { return }
        switch HotKey.record(keyCode: keyCode, modifiers: modifiers) {
        case .cancel:
            cancelRecording()
        case .reject(let problem):
            recordingProblem = problem
        case .accept(let hotKey):
            stopRecording()
            settings.openWindowShortcut = hotKey
            settings.openWindowShortcutEnabled = true
            save()
            apply()
        }
    }

    private func stopRecording() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        isRecording = false
        recordingProblem = nil
    }

    // MARK: Applying

    private func apply() {
        registrar.unregister()
        registrationError = nil
        guard let hotKey = settings.activeOpenWindowShortcut else { return }
        do {
            try registrar.register(hotKey)
        } catch .inUse {
            registrationError = "\(hotKey.displayString) já é usado por outro app. Grave outro atalho."
        } catch {
            registrationError = "Não deu para ativar \(hotKey.displayString). Grave outro atalho."
        }
    }

    /// Writes only the shortcut keys over what is on disk, so other settings (the ignored paths,
    /// saved by `IgnoredPathsModel`) are kept.
    private func save() {
        guard let url else { return }
        var saved = AppSettings.load(from: url)
        saved.openWindowShortcut = settings.openWindowShortcut
        saved.openWindowShortcutEnabled = settings.openWindowShortcutEnabled
        try? saved.save(to: url)
    }
}

extension HotKey.Modifiers {
    /// Only ⌃⌥⇧⌘ count; Caps Lock and fn (set for arrows and F keys) are ignored.
    init(_ flags: NSEvent.ModifierFlags) {
        self = []
        if flags.contains(.control) { insert(.control) }
        if flags.contains(.option) { insert(.option) }
        if flags.contains(.shift) { insert(.shift) }
        if flags.contains(.command) { insert(.command) }
    }
}
