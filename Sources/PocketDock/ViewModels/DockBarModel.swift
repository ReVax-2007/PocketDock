import AppKit
import Observation

struct DockTile: Identifiable, Equatable {
    enum Kind: Equatable {
        case finder
        case folder(UUID)
        case app(URL)
        /// A directory pinned on the right (Downloads, OneDrive…); opens as a stack.
        case stack(URL)
        case file(URL)
        case trash
    }

    /// Which part of the dock the tile is in; tiles only move within their own section.
    enum Section: Equatable { case main, open, others }

    let id: String
    let kind: Kind
    let title: String
    let running: Bool
    var section: Section = .main
    /// For a stack shown as "Contents Preview": its first items, drawn like a PocketDock folder icon.
    var preview: DockFolder?
    var trashFull = false

    /// Finder, the Trash and open-but-unpinned apps keep their place.
    var canMove: Bool {
        switch kind {
        case .finder, .trash: false
        default: section != .open
        }
    }

    /// Pinned apps and pinned folders/files can be dragged off; PocketDock folders live in the editor.
    var canRemove: Bool {
        switch kind {
        case .app: section == .main
        case .stack, .file: true
        default: false
        }
    }
}

enum DockElement: Identifiable, Equatable {
    case tile(DockTile)
    case separator(Int)

    var id: String {
        switch self {
        case .tile(let tile): tile.id
        case .separator(let index): "separator-\(index)"
        }
    }

    var tile: DockTile? {
        if case .tile(let tile) = self { return tile }
        return nil
    }
}

/// What PocketDock's dock shows, in the macOS Dock's order:
/// Finder, pinned apps and folders | open apps not in the Dock | pinned folders and files, Trash.
/// Apps that live in a PocketDock folder never get their own tile; the folder shows the running dot.
@MainActor @Observable
final class DockBarModel {
    @ObservationIgnored let store: FolderStore
    @ObservationIgnored let settings: DockBarSettings
    @ObservationIgnored let running = RunningApps.shared
    @ObservationIgnored var openFolder: (UUID, PopoverAnchor) -> Void = { _, _ in }
    @ObservationIgnored var openStack: (URL, PopoverAnchor) -> Void = { _, _ in }
    @ObservationIgnored var editFolder: (UUID) -> Void = { _ in }
    @ObservationIgnored var showSettings: () -> Void = {}
    @ObservationIgnored var showStackSettings: (URL) -> Void = { _ in }
    @ObservationIgnored var addFoldersToDock: () -> Void = {}
    @ObservationIgnored let stackSettings: StackSettingsStore
    @ObservationIgnored var turnOff: () -> Void = {}
    @ObservationIgnored private let dock: DockHelperService
    @ObservationIgnored private let pins: DockPinService
    /// Shared with folder edits, so ⌘Z in the editor or a popover undoes whichever came last.
    @ObservationIgnored private var undoManager: UndoManager { store.undoManager }
    /// The right-hand section (pinned folders and files), read in the background because checking
    /// and previewing a cloud folder can be slow. Starts empty and fills in a moment after launch.
    private(set) var others: [DockTile] = []
    @ObservationIgnored private var othersTask: Task<Void, Never>?
    /// Cached tile list. Rebuilt when anything it reads changes, and by `refresh()` for state macOS
    /// doesn't notify about (the Dock's pinned lists, folder contents, the Trash) — never per frame.
    private(set) var elements: [DockElement] = []
    @ObservationIgnored private var tracking = false
    /// Rebuilds when the Dock's pinned lists, the Trash or a pinned folder change on disk.
    @ObservationIgnored private lazy var watcher = FileWatcher { [weak self] in self?.refresh() }
    @ObservationIgnored private var icons: [String: NSImage] = [:]

    private static let finderPath = "/System/Library/CoreServices/Finder.app"

    init(store: FolderStore, dock: DockHelperService, settings: DockBarSettings, stackSettings: StackSettingsStore,
         pins: DockPinService = DockPinService()) {
        self.pins = pins
        self.store = store
        self.dock = dock
        self.settings = settings
        self.stackSettings = stackSettings
        refresh()
    }

    func refresh() {
        reloadOthers()
        rebuild()
    }

    private func reloadOthers() {
        let entries = pins.pinnedOthers().map { ($0, stackSettings.prefs(for: $0)) }
        othersTask?.cancel()
        othersTask = Task { [weak self] in
            let tiles = await Task.detached(priority: .utility) { DockBarModel.otherTiles(entries) }.value
            guard !Task.isCancelled, let self, !Self.sameContent(tiles, self.others) else { return }
            self.others = tiles
        }
    }

    /// Re-reading a folder gives its items new IDs, so tiles are compared by what they show.
    /// Comparing whole tiles would never match, and each update would trigger another re-read.
    nonisolated static func sameContent(_ a: [DockTile], _ b: [DockTile]) -> Bool {
        func key(_ tile: DockTile) -> [String] {
            [tile.id, tile.title, tile.preview.map { "\($0.grid)\($0.tint.map(String.init(describing:)) ?? "")" } ?? "-"]
                + (tile.preview?.items.map(\.location) ?? [])
        }
        return a.map(key) == b.map(key)
    }

    /// Runs off the main thread.
    nonisolated static func otherTiles(_ entries: [(URL, StackPreferences)]) -> [DockTile] {
        entries
            .filter { FileManager.default.fileExists(atPath: $0.0.path) }
            .map { url, prefs -> DockTile in
                let title = FileManager.default.displayName(atPath: url.path)
                let isDirectory = (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true
                guard isDirectory else {
                    return DockTile(id: "file-\(url.path)", kind: .file(url), title: title, running: false, section: .others)
                }
                var preview: DockFolder?
                if prefs.display == .preview {
                    var folder = StackLoader.folder(for: url, prefs: prefs)
                    folder.items = Array(folder.items.prefix(9))
                    preview = folder
                }
                return DockTile(id: "stack-\(url.path)", kind: .stack(url), title: title, running: false, section: .others, preview: preview)
            }
    }

    private func rebuild() {
        let next: [DockElement]
        if tracking {
            next = computeElements()
        } else {
            tracking = true
            next = withObservationTracking { computeElements() } onChange: { [weak self] in
                Task { @MainActor in
                    self?.tracking = false
                    // A folder's settings (e.g. contents preview) may have changed: re-read the
                    // pinned folders too. Equal results stop here, so this doesn't loop.
                    self?.refresh()
                }
            }
        }
        if next != elements { elements = next }
        let preferences = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Preferences/\(pins.domain).plist")
        let stacks = next.compactMap { element -> URL? in
            if case .stack(let url) = element.tile?.kind { return url }
            return nil
        }
        watcher.watch(files: [preferences], folders: (Self.trashURL.map { [$0] } ?? []) + stacks)
    }

    private func computeElements() -> [DockElement] {
        var result: [DockElement] = []
        for (index, section) in sections.enumerated() {
            if index > 0 { result.append(.separator(index)) }
            result += section.map(DockElement.tile)
        }
        return result
    }

    private var sections: [[DockTile]] {
        _ = dock.pinRevision
        let folders = store.folders
        var main = [DockTile(id: "finder", kind: .finder, title: "Finder", running: true)]
        var shownFolders = Set<UUID>()
        var shownApps: Set<String> = [RunningApps.normalized(Self.finderPath)]

        for pinned in pins.pinnedApps() {
            if let id = Self.folderID(fromBundleID: pinned.bundleID), let folder = folders.first(where: { $0.id == id }) {
                main.append(tile(for: folder))
                shownFolders.insert(id)
            } else if pinned.bundleID?.hasPrefix(Self.folderPrefix) != true {
                guard shownApps.insert(RunningApps.normalized(pinned.url.path)).inserted else { continue }
                main.append(tile(forAppAt: pinned.url))
            }
        }
        main += folders.filter { !shownFolders.contains($0.id) }.map(tile(for:))

        var open: [DockTile] = []
        if settings.prefs.showOpenApps {
            let foldered = Set(folders.flatMap(\.items).filter { $0.kind == .app }.map { RunningApps.normalized($0.location) })
            open = running.apps.compactMap { app in
                guard let url = app.bundleURL else { return nil }
                let path = RunningApps.normalized(url.path)
                guard !shownApps.contains(path), !foldered.contains(path) else { return nil }
                shownApps.insert(path)
                var tile = tile(forAppAt: url)
                tile.section = .open
                return tile
            }
        }

        _ = stackSettings.all // tracked, so a folder's settings change reloads `others`
        let others = self.others
        let trash = DockTile(id: "trash", kind: .trash, title: "Trash", running: false, section: .others, trashFull: !Self.trashIsEmpty)
        return [main, open, others + [trash]].filter { !$0.isEmpty }
    }

    // MARK: Actions

    func activate(_ tile: DockTile, anchor: PopoverAnchor) {
        switch tile.kind {
        case .finder:
            NSWorkspace.shared.open(URL(fileURLWithPath: Self.finderPath))
        case .folder(let id):
            openFolder(id, anchor)
        case .stack(let url):
            openStack(url, anchor)
        case .file(let url):
            NSWorkspace.shared.open(url)
        case .app(let url):
            if let app = running.app(at: url.path) {
                app.unhide()
                app.activate()
            } else {
                NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
            }
        case .trash:
            if let trash = Self.trashURL { NSWorkspace.shared.open(trash) }
        }
    }

    func menu(for tile: DockTile?) -> NSMenu {
        let menu = NSMenu()
        switch tile?.kind {
        case .folder(let id):
            menu.addItem(ClosureMenuItem("Edit Folder…") { [weak self] in self?.editFolder(id) })
            if let folder = store.folder(id), dock.isPinned(id) {
                menu.addItem(ClosureMenuItem("Remove from Dock") { [weak self] in
                    self?.recordDockChange("Remove from Dock") { self?.dock.unpin(folder) }
                })
            }
        case .app(let url):
            let pinned = pins.contains(url)
            menu.addItem(ClosureMenuItem(pinned ? "Remove from Dock" : "Keep in Dock") { [weak self] in
                guard let self else { return }
                self.recordDockChange(pinned ? "Remove from Dock" : "Keep in Dock") {
                    if pinned { self.pins.remove(url) } else { self.pinApp(url) }
                }
            })
            menu.addItem(ClosureMenuItem("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([url]) })
            if let app = running.app(at: url.path) {
                menu.addItem(.separator())
                menu.addItem(ClosureMenuItem(app.isHidden ? "Show" : "Hide") { _ = app.isHidden ? app.unhide() : app.hide() })
                menu.addItem(ClosureMenuItem("Quit") { app.terminate() })
            }
        case .stack(let url):
            menu.addItem(ClosureMenuItem("Folder Settings…") { [weak self] in self?.showStackSettings(url) })
            menu.addItem(ClosureMenuItem("Open in Finder") { NSWorkspace.shared.open(url) })
            if let openIn = DevApp.openInMenuItem(for: url) { menu.addItem(openIn) }
            menu.addItem(ClosureMenuItem("Remove from Dock") { [weak self] in
                self?.recordDockChange("Remove from Dock") { self?.pins.removeOther(url) }
            })
        case .file(let url):
            menu.addItem(ClosureMenuItem("Open") { NSWorkspace.shared.open(url) })
            menu.addItem(ClosureMenuItem("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([url]) })
            menu.addItem(ClosureMenuItem("Remove from Dock") { [weak self] in
                self?.recordDockChange("Remove from Dock") { self?.pins.removeOther(url) }
            })
        case .finder, .trash, nil:
            break
        }
        if !menu.items.isEmpty { menu.addItem(.separator()) }
        // The dock never takes keyboard focus, so undo is offered here as well as through ⌘Z.
        if undoManager.canUndo {
            menu.addItem(ClosureMenuItem(undoManager.undoMenuItemTitle) { [weak self] in self?.undoManager.undo() })
        }
        if undoManager.canRedo {
            menu.addItem(ClosureMenuItem(undoManager.redoMenuItemTitle) { [weak self] in self?.undoManager.redo() })
        }
        if undoManager.canUndo || undoManager.canRedo { menu.addItem(.separator()) }
        menu.addItem(ClosureMenuItem("Add Folder to Dock…") { [weak self] in self?.addFoldersToDock() })
        menu.addItem(ClosureMenuItem("Dock Settings…") { [weak self] in self?.showSettings() })
        menu.addItem(ClosureMenuItem("Turn Off PocketDock Dock") { [weak self] in self?.turnOff() })
        return menu
    }

    // MARK: Rearranging

    /// Saves a section's new order to the Dock's own pinned lists, so the macOS Dock matches when
    /// it comes back. Folders shown but not yet pinned are pinned at their new spot.
    func commitOrder(_ tiles: [DockTile]) {
        recordDockChange("Move Tile") { reorder(tiles) }
    }

    private func reorder(_ tiles: [DockTile]) {
        switch tiles.first(where: \.canMove)?.section {
        case .main:
            let urls = tiles.compactMap { tile -> URL? in
                switch tile.kind {
                case .app(let url): return url
                case .folder(let id):
                    guard let folder = store.folder(id), let bundle = try? dock.sync(folder) else { return nil }
                    pins.add(bundle, label: folder.name, bundleID: DockHelperService.bundleID(for: id))
                    return bundle
                default: return nil
                }
            }
            pins.reorderApps(urls)
        case .others:
            pins.reorderOthers(tiles.compactMap { tile in
                switch tile.kind {
                case .stack(let url), .file(let url): url
                default: nil
                }
            })
        default:
            return
        }
    }

    /// Dragged off the dock.
    func remove(_ tile: DockTile) {
        guard tile.canRemove else { return }
        recordDockChange("Remove from Dock") {
            switch tile.kind {
            case .app(let url): pins.remove(url)
            case .stack(let url), .file(let url): pins.removeOther(url)
            default: break
            }
        }
    }

    // MARK: Undo

    /// Makes a change to the Dock's pinned lists undoable: the lists before and after are
    /// snapshotted, and undo/redo swap between them.
    private func recordDockChange(_ name: String, _ change: () -> Void) {
        let before = pins.snapshot()
        change()
        let after = pins.snapshot()
        pinsChanged()
        guard before != after else { return }
        registerDockUndo(restoring: before, then: after, named: name)
    }

    private func registerDockUndo(restoring snapshot: DockPinService.Snapshot, then other: DockPinService.Snapshot,
                                  named name: String) {
        undoManager.registerUndo(withTarget: self) { model in
            model.pins.restore(snapshot)
            model.pinsChanged()
            // Registered while undoing, so it becomes the redo (and the other way round).
            model.registerDockUndo(restoring: other, then: snapshot, named: name)
        }
        undoManager.setActionName(name)
    }

    private func pinsChanged() {
        dock.notePinsChanged()
        refresh()
    }

    // MARK: Drops

    enum DropAction: Equatable {
        case none
        case openWith(URL)
        case addToFolder(UUID)
        case trash
        /// Keep the dropped apps (main section) or folders (right-hand section) in the dock.
        case pin(DockTile.Section)
    }

    /// What dropping `urls` on `tile` does, as in the macOS Dock: documents open with an app,
    /// anything goes into a PocketDock folder or the Trash, and apps or folders dropped elsewhere
    /// along the dock are pinned where they land.
    func dropAction(for urls: [URL], on tile: DockTile?) -> DropAction {
        guard !urls.isEmpty, urls.allSatisfy(\.isFileURL) else { return .none }
        let allApps = urls.allSatisfy { $0.pathExtension.lowercased() == "app" }
        switch tile?.kind {
        case .folder(let id): return .addToFolder(id)
        case .trash: return .trash
        case .app(let url) where !allApps: return .openWith(url)
        default: break
        }
        if allApps { return .pin(.main) }
        if urls.allSatisfy(\.isPlainDirectory) { return .pin(.others) }
        return .none
    }

    nonisolated static func operation(for action: DropAction) -> NSDragOperation {
        switch action {
        case .none: []
        case .trash: .delete
        default: .copy
        }
    }

    /// Tiles for dropped apps or folders, as they'll look once pinned (used for the drop preview).
    func dropTiles(for urls: [URL], section: DockTile.Section) -> [DockTile] {
        urls.map { url in
            if section == .main { return tile(forAppAt: url) }
            return DockTile(id: "stack-\(url.path)", kind: .stack(url), title: FileManager.default.displayName(atPath: url.path),
                            running: false, section: .others)
        }
    }

    /// Pins the dropped items and saves the section in `order` (the drop preview), as one undo step.
    func pin(_ urls: [URL], section: DockTile.Section, order: [DockElement]) {
        recordDockChange("Keep in Dock") {
            for url in urls {
                if section == .main { pinApp(url) } else { pins.addOther(url) }
            }
            reorder(order.compactMap(\.tile).filter { $0.section == section })
        }
    }

    private func pinApp(_ url: URL) {
        let name = FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
        pins.add(url, label: name, bundleID: Bundle(url: url)?.bundleIdentifier ?? "")
    }

    /// Opens with an app, adds to a folder, or moves to the Trash.
    func performDrop(_ urls: [URL], action: DropAction) -> Bool {
        switch action {
        case .openWith(let app):
            NSWorkspace.shared.open(urls, withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration())
            return true
        case .addToFolder(let id):
            return store.addItems(urls, to: id) > 0
        case .trash:
            var moved = false
            for url in urls where url.isFileURL {
                if (try? FileManager.default.trashItem(at: url, resultingItemURL: nil)) != nil { moved = true }
            }
            refresh()
            return moved
        case .none, .pin:
            return false
        }
    }

    /// The file behind an item dragged out of a PocketDock popover.
    func itemURL(id: UUID) -> URL? {
        store.folders.lazy.flatMap(\.items).first { $0.id == id }?.url
    }

    // MARK: Icons

    /// Cached per tile, since the dock redraws on every pointer move while magnifying.
    func icon(for tile: DockTile) -> NSImage {
        let key = tile.kind == .trash ? "trash-\(tile.trashFull)" : tile.id
        if let cached = icons[key] { return cached }
        let image: NSImage
        switch tile.kind {
        case .finder: image = NSWorkspace.shared.icon(forFile: Self.finderPath)
        case .app(let url), .stack(let url), .file(let url):
            image = NSWorkspace.shared.icon(forFile: RunningApps.normalized(url.path))
        case .trash:
            image = NSImage(named: tile.trashFull ? NSImage.trashFullName : NSImage.trashEmptyName) ?? NSImage()
        case .folder: image = NSImage()
        }
        image.size = NSSize(width: 256, height: 256)
        icons[key] = image
        return image
    }

    // MARK: Private

    private static let folderPrefix = "com.pocketdock.folder."

    private static var trashURL: URL? {
        try? FileManager.default.url(for: .trashDirectory, in: .userDomainMask, appropriateFor: nil, create: false)
    }

    private static var trashIsEmpty: Bool {
        guard let trash = trashURL,
              let contents = try? FileManager.default.contentsOfDirectory(atPath: trash.path)
        else { return true }
        return contents.allSatisfy { $0.hasPrefix(".") }
    }

    private func tile(for folder: DockFolder) -> DockTile {
        DockTile(id: "folder-\(folder.id)", kind: .folder(folder.id), title: folder.name, running: running.isRunning(folder))
    }

    private func tile(forAppAt url: URL) -> DockTile {
        DockTile(id: "app-\(url.path)", kind: .app(url),
                 title: FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: ""),
                 running: running.app(at: url.path) != nil)
    }

    private static func folderID(fromBundleID bundleID: String?) -> UUID? {
        guard let bundleID, bundleID.hasPrefix(folderPrefix) else { return nil }
        return UUID(uuidString: String(bundleID.dropFirst(folderPrefix.count)))
    }
}
