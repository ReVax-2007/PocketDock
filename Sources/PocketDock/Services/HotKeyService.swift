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

/// Shortcuts that open folders 1–9 (in the editor's sidebar order). Control+Option by default:
/// plain Option+digit types characters such as ™ or £, which a global shortcut would take over.
enum FolderShortcuts: String, CaseIterable, Identifiable {
    case off
    case controlOption
    case option

    var id: String { rawValue }

    var title: String {
        switch self {
        case .off: "Off"
        case .controlOption: "⌃⌥ 1–9"
        case .option: "⌥ 1–9 (replaces ⌥-digit characters)"
        }
    }

    var modifiers: UInt32? {
        switch self {
        case .off: nil
        case .controlOption: UInt32(controlKey | optionKey)
        case .option: UInt32(optionKey)
        }
    }

    /// The shortcut shown next to the folder at `index` (0-based), if it has one.
    func label(for index: Int) -> String? {
        guard index < 9 else { return nil }
        switch self {
        case .off: return nil
        case .controlOption: return "⌃⌥\(index + 1)"
        case .option: return "⌥\(index + 1)"
        }
    }

    /// Key codes for the digits 1–9 on the main keyboard row (not in numeric order).
    static let digitKeyCodes: [UInt32] = [kVK_ANSI_1, kVK_ANSI_2, kVK_ANSI_3, kVK_ANSI_4, kVK_ANSI_5,
                                          kVK_ANSI_6, kVK_ANSI_7, kVK_ANSI_8, kVK_ANSI_9].map(UInt32.init)
}

/// System-wide hotkeys through Carbon's `RegisterEventHotKey`, which (unlike a global key monitor)
/// needs no Accessibility permission and doesn't see any other keystrokes. Each shortcut has an ID;
/// a press runs the action registered for that ID.
@MainActor
final class HotKeyService {
    var onPress: () -> Void = {}
    private var registered: [UInt32: (ref: EventHotKeyRef, action: () -> Void)] = [:]
    private var handler: EventHandlerRef?
    private static let signature = OSType(0x50444B31) // "PDK1"
    private static let launcherID: UInt32 = 1
    private static let firstFolderID: UInt32 = 11
    private static let dockFocusID: UInt32 = 2

    /// ⌃⌥D puts PocketDock's dock in keyboard mode. ⌃F3 (the macOS Dock's own shortcut) is kept by
    /// macOS for its Dock, so it can't be used here.
    @discardableResult
    func registerDockFocus(_ enabled: Bool, action: @escaping () -> Void) -> Bool {
        guard enabled else {
            clear(Self.dockFocusID)
            return true
        }
        return set(Self.dockFocusID, keyCode: UInt32(kVK_ANSI_D), modifiers: UInt32(controlKey | optionKey), action: action)
    }

    /// The launcher shortcut; replaces the previous one. Returns false if macOS refused it.
    @discardableResult
    func register(_ shortcut: LauncherShortcut) -> Bool {
        guard let combo = shortcut.carbon else {
            unregister()
            return true
        }
        return set(Self.launcherID, keyCode: combo.keyCode, modifiers: combo.modifiers) { [weak self] in self?.onPress() }
    }

    func unregister() { clear(Self.launcherID) }

    /// Folder shortcuts 1–9; `open` receives the folder's 0-based position. Returns how many
    /// macOS accepted (another app may already own some).
    @discardableResult
    func register(_ shortcuts: FolderShortcuts, open: @escaping (Int) -> Void) -> Int {
        for index in 0..<9 { clear(Self.firstFolderID + UInt32(index)) }
        guard let modifiers = shortcuts.modifiers else { return 0 }
        return FolderShortcuts.digitKeyCodes.enumerated().filter { index, keyCode in
            set(Self.firstFolderID + UInt32(index), keyCode: keyCode, modifiers: modifiers) { open(index) }
        }.count
    }

    private func set(_ id: UInt32, keyCode: UInt32, modifiers: UInt32, action: @escaping () -> Void) -> Bool {
        clear(id)
        installHandlerIfNeeded()
        var ref: EventHotKeyRef?
        let status = RegisterEventHotKey(keyCode, modifiers, EventHotKeyID(signature: Self.signature, id: id),
                                         GetApplicationEventTarget(), 0, &ref)
        guard status == noErr, let ref else {
            NSLog("PocketDock: registering shortcut \(id) failed (\(status))")
            return false
        }
        registered[id] = (ref, action)
        return true
    }

    private func clear(_ id: UInt32) {
        if let entry = registered.removeValue(forKey: id) { UnregisterEventHotKey(entry.ref) }
    }

    private func pressed(_ id: UInt32) {
        registered[id]?.action()
    }

    private func installHandlerIfNeeded() {
        guard handler == nil else { return }
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let context = Unmanaged.passUnretained(self).toOpaque()
        InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
            guard let event, let context else { return OSStatus(eventNotHandledErr) }
            var hotKey = EventHotKeyID()
            let status = GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                           nil, MemoryLayout<EventHotKeyID>.size, nil, &hotKey)
            guard status == noErr else { return status }
            let service = Unmanaged<HotKeyService>.fromOpaque(context).takeUnretainedValue()
            MainActor.assumeIsolated { service.pressed(hotKey.id) }
            return noErr
        }, 1, &spec, context, &handler)
    }
}
