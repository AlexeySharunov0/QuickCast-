import AppKit
import Carbon.HIToolbox
import QuickCastCore

/// Registers a configurable global hotkey (⌥ + ⌘ + key) via the Carbon event manager.
final class HotKeyManager {
    static let shared = HotKeyManager()

    private var hotKeyRef: EventHotKeyRef?
    private var eventHandler: EventHandlerRef?
    private var action: (@MainActor () -> Void)?

    func register(preset: HotKeyPreset, action: @escaping @MainActor () -> Void) {
        unregister()
        guard preset != .off else { return }
        let (keyCode, modifiers) = Self.parameters(for: preset)
        self.action = action

        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        InstallEventHandler(
            GetApplicationEventTarget(),
            { _, _, userData -> OSStatus in
                guard let userData else { return OSStatus(eventNotHandledErr) }
                let manager = Unmanaged<HotKeyManager>.fromOpaque(userData).takeUnretainedValue()
                manager.fire()
                return noErr
            },
            1,
            &eventType,
            Unmanaged.passUnretained(self).toOpaque(),
            &eventHandler
        )

        var hotKeyID = EventHotKeyID(signature: OSType(0x5143_4B54), id: 1) // 'QCKT'
        let status = RegisterEventHotKey(keyCode, modifiers, hotKeyID, GetApplicationEventTarget(), 0, &hotKeyRef)
        if status != noErr {
            QCLog.log("hotkey: register failed (\(status))")
        } else {
            QCLog.log("hotkey: registered \(preset.rawValue)")
        }
    }

    func unregister() {
        if let hotKeyRef {
            UnregisterEventHotKey(hotKeyRef)
            self.hotKeyRef = nil
        }
        if let eventHandler {
            RemoveEventHandler(eventHandler)
            self.eventHandler = nil
        }
        action = nil
    }

    private func fire() {
        DispatchQueue.main.async { [action] in
            MainActor.assumeIsolated { action?() }
        }
    }

    private static func parameters(for preset: HotKeyPreset) -> (UInt32, UInt32) {
        let modifiers = UInt32(optionKey | cmdKey)
        switch preset {
        case .slash: return (UInt32(kVK_ANSI_Slash), modifiers)
        case .k: return (UInt32(kVK_ANSI_K), modifiers)
        case .space: return (UInt32(kVK_Space), modifiers)
        case .off: return (0, 0)
        }
    }
}
