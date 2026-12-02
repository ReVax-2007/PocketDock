import AppKit
import CoreServices
import Observation

/// Generates one lightweight `.app` per folder at
/// `~/Library/Application Support/PocketDock/Folders/<id>/<Name>.app`.
///
/// Bundle layout:
///   Contents/Info.plist          PDFolderID, LSUIElement, CFBundleIconFile
///   Contents/MacOS/FolderLauncher  copied from PocketDock.app; opens pocketdock://open/<id>
///   Contents/Resources/FolderIcon.icns, also applied as the bundle's Finder custom icon
///
/// The bundle itself is not code-signed: the launcher carries its own signature, which doesn't
/// depend on the bundle, and a sealed bundle stops launching once the custom icon is added.
@MainActor @Observable
final class DockHelperService {
    /// A pinned folder was renamed; the Dock shows the new label after a relaunch.
    private(set) var needsDockRefresh = false
    /// Bumped on pin changes so views reading `isPinned` re-render.
    private(set) var pinRevision = 0

    @ObservationIgnored private let root: URL
    @ObservationIgnored private let pins: DockPinService
    @ObservationIgnored private let launcherSource: URL?
    @ObservationIgnored private let folderLookup: (UUID) -> DockFolder?
    @ObservationIgnored private let isFolderRunning: (DockFolder) -> Bool
    /// Extra input to the icon signature that the folder itself doesn't record (loaded link icons).
    @ObservationIgnored private let iconExtras: (DockFolder) -> String
    @ObservationIgnored private var pending: [UUID: Task<Void, Never>] = [:]

    init(root: URL = AppPaths.folders,
         pins: DockPinService = DockPinService(),
         launcherSource: URL? = DockHelperService.bundledLauncher(),
         isFolderRunning: @escaping (DockFolder) -> Bool = { _ in false },
         iconExtras: @escaping (DockFolder) -> String = { _ in "" },
         folderLookup: @escaping (UUID) -> DockFolder?) {
        self.isFolderRunning = isFolderRunning
        self.iconExtras = iconExtras
        self.root = root
        self.pins = pins
        self.launcherSource = launcherSource
        self.folderLookup = folderLookup
    }

    nonisolated static func bundledLauncher() -> URL? {
        if let url = Bundle.main.url(forAuxiliaryExecutable: "FolderLauncher") { return url }
        let sibling = Bundle.main.executableURL?.deletingLastPathComponent().appendingPathComponent("FolderLauncher")
        return sibling.flatMap { FileManager.default.isExecutableFile(atPath: $0.path) ? $0 : nil }
    }

    static func bundleID(for id: UUID) -> String {
        "com.pocketdock.folder.\(id.uuidString.lowercased())"
    }

    static func safeFileName(_ name: String) -> String {
        let cleaned = name
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: ".")))
        return cleaned.isEmpty ? "Folder" : String(cleaned.prefix(60))
    }

    func intendedBundleURL(for folder: DockFolder) -> URL {
        root.appendingPathComponent(folder.id.uuidString, isDirectory: true)
            .appendingPathComponent(Self.safeFileName(folder.name) + ".app", isDirectory: true)
    }

    func existingBundle(for id: UUID) -> URL? {
        let dir = root.appendingPathComponent(id.uuidString, isDirectory: true)
        let children = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
        return children.first { $0.pathExtension == "app" }
    }

    func isPinned(_ id: UUID) -> Bool {
        _ = pinRevision
        return existingBundle(for: id).map(pins.contains) ?? false
    }

    // MARK: Sync

    /// Coalesces rapid edits (typing a name, dragging items) into one rebuild.
    func scheduleSync(_ id: UUID) {
        pending[id]?.cancel()
        pending[id] = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled, let self, let folder = self.folderLookup(id) else { return }
            self.pending[id] = nil
            do { try self.sync(folder) } catch { NSLog("PocketDock: helper sync failed for \(folder.name): \(error)") }
        }
    }

    /// Creates or updates the folder's bundle. A pinned bundle is only renamed when
    /// `allowMove` is set, because the Dock tile keeps pointing at the old path until the Dock relaunches.
    @discardableResult
    func sync(_ folder: DockFolder, allowMove: Bool? = nil) throws -> URL {
        let fm = FileManager.default
        let intended = intendedBundleURL(for: folder)
        var bundle = intended
        let wasPinned: Bool

        if let existing = existingBundle(for: folder.id) {
            wasPinned = pins.contains(existing)
            if existing.lastPathComponent != intended.lastPathComponent {
                if allowMove ?? !wasPinned {
                    try fm.moveItem(at: existing, to: intended)
                    if wasPinned {
                        pins.replace(existing, with: intended, label: folder.name, bundleID: Self.bundleID(for: folder.id))
                    }
                } else {
                    bundle = existing
                    needsDockRefresh = true
                }
            }
        } else {
            wasPinned = false
        }

        let contents = bundle.appendingPathComponent("Contents", isDirectory: true)
        let macOS = contents.appendingPathComponent("MacOS", isDirectory: true)
        let resources = contents.appendingPathComponent("Resources", isDirectory: true)
        try fm.createDirectory(at: macOS, withIntermediateDirectories: true)
        try fm.createDirectory(at: resources, withIntermediateDirectories: true)

        // Bundles from earlier builds were sealed; a custom icon breaks that seal and stops the launch.
        let legacySeal = contents.appendingPathComponent("_CodeSignature", isDirectory: true)
        if fm.fileExists(atPath: legacySeal.path) { try fm.removeItem(at: legacySeal) }

        var changed = try installLauncher(into: macOS)

        let plistURL = contents.appendingPathComponent("Info.plist")
        let oldInfo = (try? Data(contentsOf: plistURL))
            .flatMap { try? PropertyListSerialization.propertyList(from: $0, format: nil) as? [String: Any] }
        let running = isFolderRunning(folder)
        let extras = iconExtras(folder)
        let signature = folder.iconSignature + (running ? "-running" : "") + (extras.isEmpty ? "" : "-links:\(extras)")
        let iconURL = resources.appendingPathComponent("FolderIcon.icns")
        let iconChanged = oldInfo?["PDIconSignature"] as? String != signature || !fm.fileExists(atPath: iconURL.path)
        if iconChanged {
            try IconCompositor.writeICNS(for: folder, running: running, to: iconURL)
            changed = true
        }

        let info = Self.infoPlist(for: folder, signature: signature)
        if oldInfo.map({ !NSDictionary(dictionary: $0).isEqual(to: info) }) ?? true {
            let data = try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
            try data.write(to: plistURL, options: .atomic)
            changed = true
        }

        if changed {
            try? fm.setAttributes([.modificationDate: Date()], ofItemAtPath: bundle.path)
            LSRegisterURL(bundle as CFURL, true)
        }
        // A Finder custom icon is what makes the Dock redraw a pinned tile without relaunching.
        if iconChanged || !fm.fileExists(atPath: bundle.appendingPathComponent("Icon\r").path),
           let image = NSImage(contentsOf: iconURL) {
            NSWorkspace.shared.setIcon(image, forFile: bundle.path, options: [])
        }
        // The Dock only rereads a tile's label when it relaunches.
        if wasPinned && oldInfo != nil && oldInfo?["CFBundleName"] as? String != folder.name {
            needsDockRefresh = true
        }
        return bundle
    }

    func syncAll(_ folders: [DockFolder]) {
        for folder in folders {
            do { try sync(folder) } catch { NSLog("PocketDock: helper sync failed for \(folder.name): \(error)") }
        }
    }

    // MARK: Dock

    func pin(_ folders: [DockFolder]) throws {
        for folder in folders {
            let bundle = try sync(folder, allowMove: true)
            pins.add(bundle, label: folder.name, bundleID: Self.bundleID(for: folder.id))
        }
        finishDockChange()
    }

    func unpin(_ folder: DockFolder) {
        if let bundle = existingBundle(for: folder.id), pins.remove(bundle) {
            finishDockChange()
        }
    }

    /// Applies pending renames and relaunches the Dock so pinned icons pick up changes.
    func refreshDock(_ folders: [DockFolder]) {
        for folder in folders {
            do { try sync(folder, allowMove: true) } catch { NSLog("PocketDock: helper sync failed for \(folder.name): \(error)") }
        }
        finishDockChange()
    }

    /// Removes the bundle and its Dock tile.
    func remove(_ id: UUID) {
        pending[id]?.cancel()
        pending[id] = nil
        if let bundle = existingBundle(for: id), pins.remove(bundle) {
            finishDockChange()
        }
        try? FileManager.default.removeItem(at: root.appendingPathComponent(id.uuidString, isDirectory: true))
    }

    /// For pin edits made directly through `DockPinService` (dock rearranging), so pin state refreshes.
    func notePinsChanged() { pinRevision += 1 }

    private func finishDockChange() {
        pins.restartDock()
        needsDockRefresh = false
        pinRevision += 1
    }

    // MARK: Bundle pieces

    private func installLauncher(into macOS: URL) throws -> Bool {
        guard let source = launcherSource else {
            throw CocoaError(.fileNoSuchFile, userInfo: [NSLocalizedDescriptionKey: "FolderLauncher is missing from the PocketDock app bundle."])
        }
        let dest = macOS.appendingPathComponent("FolderLauncher")
        let sourceData = try Data(contentsOf: source)
        if let existing = try? Data(contentsOf: dest), existing == sourceData { return false }
        try sourceData.write(to: dest, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: dest.path)
        return true
    }

    private static func infoPlist(for folder: DockFolder, signature: String) -> [String: Any] {
        [
            "CFBundleExecutable": "FolderLauncher",
            "CFBundleIdentifier": bundleID(for: folder.id),
            "CFBundleName": folder.name,
            "CFBundleDisplayName": folder.name,
            "CFBundlePackageType": "APPL",
            "CFBundleShortVersionString": "1.0",
            "CFBundleVersion": "1",
            "CFBundleIconFile": "FolderIcon",
            "LSMinimumSystemVersion": "14.0",
            "LSUIElement": true,
            "NSHighResolutionCapable": true,
            "PDFolderID": folder.id.uuidString,
            "PDIconSignature": signature,
        ]
    }
}
