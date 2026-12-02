import Carbon.HIToolbox
import Foundation

/// The shortcut that opens the launcher. A fixed list keeps it simple and avoids system shortcuts
/// (⌘Space is Spotlight, ⌃Space switches input sources).
enum LauncherShortcut: String, CaseIterable, Identifiable {
    case off
    case optionSpace
    case controlOptionSpace
    case shiftOptionSpace

    var id: String { rawValue }

    var title: String {
        switch self {
        case .off: "Off"
        case .optionSpace: "⌥ Space"
        case .controlOptionSpace: "⌃⌥ Space"
        case .shiftOptionSpace: "⇧⌥ Space"
        }
    }

    /// Carbon key code and modifier mask.
    var carbon: (keyCode: UInt32, modifiers: UInt32)? {
        let space = UInt32(kVK_Space)
        switch self {
        case .off: return nil
        case .optionSpace: return (space, UInt32(optionKey))
        case .controlOptionSpace: return (space, UInt32(controlKey | optionKey))
        case .shiftOptionSpace: return (space, UInt32(shiftKey | optionKey))
        }
    }
}

/// A system-wide hotkey through Carbon's `RegisterEventHotKey`, which (unlike a global key monitor)
/// needs no Accessibility permission and doesn't see any other keystrokes.
@MainActor
final class HotKeyService {
    var onPress: () -> Void = {}
    private var hotKey: EventHotKeyRef?
    private var handler: EventHandlerRef?

    /// Replaces any current registration. Returns false if macOS refused the combination.
    @discardableResult
    func register(_ shortcut: LauncherShortcut) -> Bool {
        unregister()
        guard let combo = shortcut.carbon else { return true }
        installHandlerIfNeeded()
        let id = EventHotKeyID(signature: OSType(0x50444B31), id: 1) // "PDK1"
        let status = RegisterEventHotKey(combo.keyCode, combo.modifiers, id, GetApplicationEventTarget(), 0, &hotKey)
        if status != noErr {
            NSLog("PocketDock: registering the launcher shortcut failed (\(status))")
            hotKey = nil
        }
        return status == noErr
    }

    func unregister() {
        if let hotKey { UnregisterEventHotKey(hotKey) }
        hotKey = nil
    }

    private func installHandlerIfNeeded() {
        guard handler == nil else { return }
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let context = Unmanaged.passUnretained(self).toOpaque()
        InstallEventHandler(GetApplicationEventTarget(), { _, _, context in
            guard let context else { return OSStatus(eventNotHandledErr) }
            let service = Unmanaged<HotKeyService>.fromOpaque(context).takeUnretainedValue()
            MainActor.assumeIsolated { service.onPress() }
            return noErr
        }, 1, &spec, context, &handler)
    }
}
