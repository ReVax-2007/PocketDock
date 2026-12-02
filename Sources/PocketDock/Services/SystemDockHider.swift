import Foundation

/// Hides the macOS Dock by turning on auto-hide with a very long reveal delay, after saving
/// the user's own values. The saved values live in PocketDock's defaults, so they survive a
/// crash; `DockRestoreWatcher` puts them back if PocketDock exits without restoring them.
struct SystemDockHider {
    var domain = "com.apple.dock"
    var store = UserDefaults.standard
    var restartDock: () -> Void = { DockPinService().restartDock() }

    private static let savedKey = "SavedSystemDockSettings"
    /// The PocketDock process currently responsible for the hidden Dock.
    private static let ownerKey = "PocketDockOwnerPID"
    private static let keys = ["autohide", "autohide-delay"]
    private static let hiddenDelay = 1000.0

    var isHiding: Bool { store.dictionary(forKey: Self.savedKey) != nil }

    /// The user's own value for a Dock setting, even while PocketDock has overridden it.
    func originalValue(_ key: String) -> Any? {
        if let saved = store.dictionary(forKey: Self.savedKey) { return saved[key] }
        return value(key)
    }

    func hide(owner: pid_t = getpid()) {
        var saved = store.dictionary(forKey: Self.savedKey) ?? Self.keys.reduce(into: [String: Any]()) { saved, key in
            if let value = CFPreferencesCopyAppValue(key as CFString, domain as CFString) { saved[key] = value }
        }
        saved[Self.ownerKey] = Int(owner)
        store.set(saved, forKey: Self.savedKey)
        let alreadyApplied = value("autohide") as? Bool == true
            && (value("autohide-delay") as? NSNumber)?.doubleValue == Self.hiddenDelay
        guard !alreadyApplied else { return }
        set("autohide", true)
        set("autohide-delay", Self.hiddenDelay)
        CFPreferencesAppSynchronize(domain as CFString)
        restartDock()
    }

    /// Restores only if `pid` still owns the hidden Dock. A watcher for an old PocketDock must not
    /// undo the Dock that a newer, still-running PocketDock has just hidden.
    func restore(ifOwnedBy pid: pid_t) {
        guard let owner = store.dictionary(forKey: Self.savedKey)?[Self.ownerKey] as? Int, owner == Int(pid) else { return }
        restore()
    }

    /// Puts back exactly what was there before, removing keys that didn't exist.
    func restore() {
        guard let saved = store.dictionary(forKey: Self.savedKey) else { return }
        for key in Self.keys { set(key, saved[key]) }
        CFPreferencesAppSynchronize(domain as CFString)
        store.removeObject(forKey: Self.savedKey)
        restartDock()
    }

    private func value(_ key: String) -> Any? {
        CFPreferencesAppSynchronize(domain as CFString)
        return CFPreferencesCopyAppValue(key as CFString, domain as CFString)
    }

    private func set(_ key: String, _ value: Any?) {
        CFPreferencesSetAppValue(key as CFString, value as CFPropertyList?, domain as CFString)
    }
}
