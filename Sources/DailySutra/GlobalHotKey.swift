import Carbon.HIToolbox

/// ⌃⌥S from any app. Carbon's hot key API needs no Accessibility permission,
/// unlike a global NSEvent monitor.
@MainActor
final class GlobalHotKey {
    private var hotKey: EventHotKeyRef?
    private var handler: EventHandlerRef?
    private let action: @MainActor () -> Void

    init(action: @escaping @MainActor () -> Void) { self.action = action }

    /// Returns false when macOS refuses the registration.
    func setEnabled(_ enabled: Bool) -> Bool {
        guard enabled else {
            if let hotKey { UnregisterEventHotKey(hotKey) }
            hotKey = nil
            return true
        }
        guard hotKey == nil else { return true }
        guard installHandler() else { return false }
        let id = EventHotKeyID(signature: 0x5355_5452, id: 1)   // "SUTR"
        return RegisterEventHotKey(UInt32(kVK_ANSI_S), UInt32(controlKey | optionKey), id,
                                   GetApplicationEventTarget(), 0, &hotKey) == noErr
    }

    private func installHandler() -> Bool {
        guard handler == nil else { return true }
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        // Unretained: AppDelegate owns this object for the life of the app.
        return InstallEventHandler(GetApplicationEventTarget(), { _, _, context in
            guard let context else { return OSStatus(eventNotHandledErr) }
            MainActor.assumeIsolated {
                Unmanaged<GlobalHotKey>.fromOpaque(context).takeUnretainedValue().action()
            }
            return noErr
        }, 1, &spec, Unmanaged.passUnretained(self).toOpaque(), &handler) == noErr
    }
}
