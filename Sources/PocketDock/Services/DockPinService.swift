import Foundation

/// Reads and edits the Dock's `persistent-apps` list. The Dock only rereads it on relaunch,
/// so callers batch edits and then call `restartDock()`.
struct DockPinService {
    var domain = "com.apple.dock"
    private static let appsKey = "persistent-apps"
    private static let othersKey = "persistent-others"

    /// Both pinned lists as they are now, for undo.
    struct Snapshot: Equatable {
        fileprivate let apps: NSArray
        fileprivate let others: NSArray

        static func == (a: Snapshot, b: Snapshot) -> Bool {
            a.apps.isEqual(b.apps) && a.others.isEqual(b.others)
        }
    }

    func snapshot() -> Snapshot {
        Snapshot(apps: entries() as NSArray, others: entries(Self.othersKey) as NSArray)
    }

    /// Puts both pinned lists back exactly as `snapshot` recorded them.
    func restore(_ snapshot: Snapshot) {
        write(snapshot.apps as? [[String: Any]] ?? [])
        write(snapshot.others as? [[String: Any]] ?? [], key: Self.othersKey)
    }

    /// The Dock's pinned apps in order (file tiles only; folders, spacers and documents are skipped).
    func pinnedApps() -> [(url: URL, bundleID: String?)] {
        entries().compactMap { entry in
            guard let path = Self.path(of: entry), path.hasSuffix(".app") else { return nil }
            let tile = entry["tile-data"] as? [String: Any]
            return (URL(fileURLWithPath: path), tile?["bundle-identifier"] as? String)
        }
    }

    /// The right-hand section: Downloads, OneDrive and other pinned folders or files.
    func pinnedOthers() -> [URL] {
        entries(Self.othersKey).compactMap { Self.path(of: $0).map { URL(fileURLWithPath: $0) } }
    }

    /// Pins a directory to the right-hand section, shown as a folder and sorted by name.
    func addOther(_ directory: URL) {
        let path = directory.standardizedFileURL.path
        var list = entries(Self.othersKey)
        guard !list.contains(where: { Self.path(of: $0) == path }) else { return }
        list.append([
            "tile-type": "directory-tile",
            "tile-data": [
                "file-label": FileManager.default.displayName(atPath: path),
                "file-type": 2,
                "arrangement": 1,
                "displayas": 1,
                "showas": 0,
                "preferreditemsize": -1,
                "file-data": [
                    "_CFURLString": URL(fileURLWithPath: path, isDirectory: true).absoluteString,
                    "_CFURLStringType": 15,
                ],
            ] as [String: Any],
        ])
        write(list, key: Self.othersKey)
    }

    @discardableResult
    func removeOther(_ url: URL) -> Bool {
        let list = entries(Self.othersKey)
        let kept = list.filter { Self.path(of: $0) != url.standardizedFileURL.path }
        guard kept.count != list.count else { return false }
        write(kept, key: Self.othersKey)
        return true
    }

    /// Replaces each group of pinned apps with its folder, in the slot of the group's first app.
    func applyConversion(_ groups: [(apps: [URL], bundle: URL, label: String, bundleID: String)]) {
        let folders = groups.map { ($0.apps, Self.entry(for: $0.bundle, label: $0.label, bundleID: $0.bundleID)) }
        write(DockConversion.converted(entries(), replacing: folders, path: Self.path(of:)))
    }

    /// Saves the whole Dock configuration (`defaults export`), so any change can be put back with
    /// `defaults import com.apple.dock <file> && killall Dock`.
    func backup(to directory: URL) throws -> URL {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
        let file = directory.appendingPathComponent("dock-\(stamp).plist")
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/defaults")
        process.arguments = ["export", domain, file.path]
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            throw CocoaError(.fileWriteUnknown, userInfo: [NSLocalizedDescriptionKey: "Backing up the Dock settings failed."])
        }
        return file
    }

    /// Puts these pinned apps in this order; anything not listed keeps its place after them.
    func reorderApps(_ urls: [URL]) { reorder(urls, key: Self.appsKey) }

    func reorderOthers(_ urls: [URL]) { reorder(urls, key: Self.othersKey) }

    private func reorder(_ urls: [URL], key: String) {
        let list = entries(key)
        let paths = urls.map { $0.standardizedFileURL.path }
        let listed = paths.compactMap { path in list.first { Self.path(of: $0) == path } }
        let rest = list.filter { entry in !paths.contains { $0 == Self.path(of: entry) } }
        write(listed + rest, key: key)
    }

    func contains(_ bundle: URL) -> Bool {
        entries().contains { Self.path(of: $0) == bundle.standardizedFileURL.path }
    }

    func add(_ bundle: URL, label: String, bundleID: String) {
        guard !contains(bundle) else { return }
        var list = entries()
        list.append(Self.entry(for: bundle, label: label, bundleID: bundleID))
        write(list)
    }

    @discardableResult
    func remove(_ bundle: URL) -> Bool {
        let list = entries()
        let kept = list.filter { Self.path(of: $0) != bundle.standardizedFileURL.path }
        guard kept.count != list.count else { return false }
        write(kept)
        return true
    }

    /// Points an existing tile at a moved bundle, keeping its position in the Dock.
    @discardableResult
    func replace(_ old: URL, with new: URL, label: String, bundleID: String) -> Bool {
        var list = entries()
        guard let index = list.firstIndex(where: { Self.path(of: $0) == old.standardizedFileURL.path }) else { return false }
        list[index] = Self.entry(for: new, label: label, bundleID: bundleID)
        write(list)
        return true
    }

    func restartDock() {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/killall")
        process.arguments = ["Dock"]
        try? process.run()
    }

    // MARK: Private

    private func entries(_ key: String = appsKey) -> [[String: Any]] {
        CFPreferencesAppSynchronize(domain as CFString)
        return CFPreferencesCopyAppValue(key as CFString, domain as CFString) as? [[String: Any]] ?? []
    }

    private func write(_ list: [[String: Any]], key: String = appsKey) {
        CFPreferencesSetAppValue(key as CFString, list as CFArray, domain as CFString)
        CFPreferencesAppSynchronize(domain as CFString)
    }

    private static func path(of entry: [String: Any]) -> String? {
        guard let tile = entry["tile-data"] as? [String: Any],
              let file = tile["file-data"] as? [String: Any],
              let string = file["_CFURLString"] as? String,
              let url = URL(string: string)
        else { return nil }
        return url.standardizedFileURL.path
    }

    private static func entry(for bundle: URL, label: String, bundleID: String) -> [String: Any] {
        let fileURL = URL(fileURLWithPath: bundle.standardizedFileURL.path, isDirectory: true)
        return [
            "tile-type": "file-tile",
            "tile-data": [
                "file-label": label,
                "bundle-identifier": bundleID,
                "file-type": 41,
                "file-data": [
                    "_CFURLString": fileURL.absoluteString,
                    "_CFURLStringType": 15,
                ],
            ] as [String: Any],
        ]
    }
}
