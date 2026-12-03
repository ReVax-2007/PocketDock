import Foundation
import Observation

struct DockBarPreferences: Codable, Equatable {
    enum Position: String, Codable, CaseIterable, Identifiable {
        case left, bottom, right
        var id: String { rawValue }
        var title: String { rawValue.capitalized }
        var edge: PopoverAnchor.Edge {
            switch self {
            case .left: .left
            case .bottom: .bottom
            case .right: .right
            }
        }
    }

    enum Display: String, Codable, CaseIterable, Identifiable {
        /// The display with the menu bar.
        case main
        /// Moves to whichever display you push the pointer against the dock edge of, like the macOS Dock.
        case followPointer
        var id: String { rawValue }
        var title: String { self == .main ? "Main display" : "Display with pointer" }
    }

    var position: Position = .bottom
    var iconSize: Double = 56
    var magnify = false
    var magnifiedSize: Double = 96
    var autoHide = false
    var showOpenApps = true
    var display: Display = .followPointer

    init() {}

    /// Settings saved before an option existed keep everything else and take that option's default,
    /// instead of failing to decode and resetting everything.
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = DockBarPreferences()
        position = try values.decodeIfPresent(Position.self, forKey: .position) ?? defaults.position
        iconSize = try values.decodeIfPresent(Double.self, forKey: .iconSize) ?? defaults.iconSize
        magnify = try values.decodeIfPresent(Bool.self, forKey: .magnify) ?? defaults.magnify
        magnifiedSize = try values.decodeIfPresent(Double.self, forKey: .magnifiedSize) ?? defaults.magnifiedSize
        autoHide = try values.decodeIfPresent(Bool.self, forKey: .autoHide) ?? defaults.autoHide
        showOpenApps = try values.decodeIfPresent(Bool.self, forKey: .showOpenApps) ?? defaults.showOpenApps
        display = try values.decodeIfPresent(Display.self, forKey: .display) ?? defaults.display
    }

    static let sizeRange: ClosedRange<Double> = 24...128

    /// Keeps the magnified size at or above the icon size.
    mutating func clamp() {
        iconSize = min(max(iconSize, Self.sizeRange.lowerBound), Self.sizeRange.upperBound)
        magnifiedSize = min(max(magnifiedSize, iconSize), Self.sizeRange.upperBound)
    }
}

/// PocketDock's dock settings. First use copies them from the macOS Dock so the switch looks familiar.
@MainActor @Observable
final class DockBarSettings {
    private(set) var prefs: DockBarPreferences
    /// Kept apart from `prefs` so adding it doesn't reset saved dock settings.
    private(set) var launcherShortcut: LauncherShortcut
    @ObservationIgnored var onChange: (() -> Void)?
    @ObservationIgnored private let defaults: UserDefaults
    private static let key = "DockBarPreferences"
    private static let shortcutKey = "LauncherShortcut"
    private(set) var folderShortcuts: FolderShortcuts
    private static let folderShortcutsKey = "FolderShortcuts"

    func setFolderShortcuts(_ shortcuts: FolderShortcuts) {
        guard shortcuts != folderShortcuts else { return }
        folderShortcuts = shortcuts
        defaults.set(shortcuts.rawValue, forKey: Self.folderShortcutsKey)
        onChange?()
    }

    func setLauncherShortcut(_ shortcut: LauncherShortcut) {
        guard shortcut != launcherShortcut else { return }
        launcherShortcut = shortcut
        defaults.set(shortcut.rawValue, forKey: Self.shortcutKey)
        onChange?()
    }

    init(defaults: UserDefaults = .standard, systemDock: SystemDockHider = SystemDockHider()) {
        self.defaults = defaults
        launcherShortcut = defaults.string(forKey: Self.shortcutKey).flatMap(LauncherShortcut.init(rawValue:)) ?? .optionSpace
        folderShortcuts = defaults.string(forKey: Self.folderShortcutsKey).flatMap(FolderShortcuts.init(rawValue:)) ?? .controlOption
        if let data = defaults.data(forKey: Self.key), let saved = try? JSONDecoder().decode(DockBarPreferences.self, from: data) {
            prefs = saved
        } else {
            prefs = Self.seed(from: systemDock)
        }
    }

    func update(_ change: (inout DockBarPreferences) -> Void) {
        var next = prefs
        change(&next)
        next.clamp()
        guard next != prefs else { return }
        prefs = next
        if let data = try? JSONEncoder().encode(next) { defaults.set(data, forKey: Self.key) }
        onChange?()
    }

    static func seed(from systemDock: SystemDockHider) -> DockBarPreferences {
        let dock = UserDefaults(suiteName: systemDock.domain)
        var prefs = DockBarPreferences()
        prefs.position = DockBarPreferences.Position(rawValue: dock?.string(forKey: "orientation") ?? "") ?? .bottom
        if let size = dock?.object(forKey: "tilesize") as? NSNumber { prefs.iconSize = size.doubleValue }
        prefs.magnify = dock?.bool(forKey: "magnification") ?? false
        if let large = dock?.object(forKey: "largesize") as? NSNumber { prefs.magnifiedSize = large.doubleValue }
        prefs.autoHide = (systemDock.originalValue("autohide") as? NSNumber)?.boolValue ?? false
        prefs.clamp()
        return prefs
    }
}
