import Carbon.HIToolbox
import NotchestraCore

enum HotKeyRegistrationError: Error, Equatable {
    /// Another app (or another registration of this one) already has the combination.
    case inUse
    case failed(OSStatus)
}

/// Registers shortcuts with the system. Replaced by a fake in snapshots.
@MainActor
protocol HotKeyRegistering: AnyObject {
    /// Called on the main thread when the registered shortcut is pressed in any app.
    var onPress: (() -> Void)? { get set }
    func register(_ hotKey: HotKey) throws(HotKeyRegistrationError)
    func unregister()
}

/// A system-wide shortcut through Carbon's `RegisterEventHotKey`. It does not need the Accessibility
/// permission (unlike a global `NSEvent` monitor) and swallows the key press, so the frontmost app
/// does not also get it. Carbon is a system framework, not a new dependency. Lives as long as the app.
@MainActor
final class GlobalHotKey: HotKeyRegistering {
    /// 'NCHS'
    nonisolated static let signature: OSType = 0x4E43_4853
    private static var nextId: UInt32 = 1

    var onPress: (() -> Void)?
    let id: UInt32
    private var hotKeyRef: EventHotKeyRef?
    private var handlerRef: EventHandlerRef?

    init() {
        id = Self.nextId
        Self.nextId += 1
    }

    func register(_ hotKey: HotKey) throws(HotKeyRegistrationError) {
        unregister()
        try installHandlerIfNeeded()
        var ref: EventHotKeyRef?
        let status = RegisterEventHotKey(
            UInt32(hotKey.keyCode), hotKey.carbonModifiers, EventHotKeyID(signature: Self.signature, id: id),
            GetApplicationEventTarget(), 0, &ref
        )
        if status == OSStatus(eventHotKeyExistsErr) { throw .inUse }
        guard status == noErr, let ref else { throw .failed(status) }
        hotKeyRef = ref
    }

    func unregister() {
        if let hotKeyRef { UnregisterEventHotKey(hotKeyRef) }
        hotKeyRef = nil
    }

    private func installHandlerIfNeeded() throws(HotKeyRegistrationError) {
        guard handlerRef == nil else { return }
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let context = Unmanaged.passUnretained(self).toOpaque()
        let status = InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
            guard let event, let context else { return OSStatus(eventNotHandledErr) }
            var pressed = EventHotKeyID()
            let status = GetEventParameter(
                event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                MemoryLayout<EventHotKeyID>.size, nil, &pressed
            )
            guard status == noErr, pressed.signature == GlobalHotKey.signature else { return OSStatus(eventNotHandledErr) }
            // Carbon delivers application events on the main thread.
            return MainActor.assumeIsolated {
                let hotKey = Unmanaged<GlobalHotKey>.fromOpaque(context).takeUnretainedValue()
                guard pressed.id == hotKey.id else { return OSStatus(eventNotHandledErr) }
                hotKey.onPress?()
                return noErr
            }
        }, 1, &spec, context, &handlerRef)
        guard status == noErr else { throw .failed(status) }
    }
}
