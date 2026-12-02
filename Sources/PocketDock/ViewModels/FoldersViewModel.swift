import AppKit
import Observation
import ServiceManagement
import UniformTypeIdentifiers

/// User intents shared by the editor window and the menu bar.
@MainActor @Observable
final class FoldersViewModel {
    let store: FolderStore
    let dock: DockHelperService
    @ObservationIgnored var showEditor: (UUID?) -> Void = { _ in }
    @ObservationIgnored var setDockReplacement: (Bool) -> Void = { _ in }
    @ObservationIgnored var showDockSettings: () -> Void = {}
    @ObservationIgnored var dockContentsChanged: () -> Void = {}
    @ObservationIgnored var showConvertDock: () -> Void = {}
    @ObservationIgnored var refreshSmartFolders: () -> Void = {}

    init(store: FolderStore, dock: DockHelperService) {
        self.store = store
        self.dock = dock
    }

    // MARK: Folders

    @discardableResult
    func newFolder(name: String = "New Folder", items: [FolderItem] = []) -> DockFolder {
        let folder = store.createFolder(name: uniqueName(name), items: items)
        showEditor(folder.id)
        return folder
    }

    func newFolder(from template: AppTemplate) {
        Task {
            let urls = await AppCatalog.apps(for: template)
            guard !urls.isEmpty else {
                Alerts.info("No \(template.name.lowercased()) found", "PocketDock found no matching apps in your Applications folders.")
                return
            }
            newFolder(name: template.name, items: urls.map(FolderItem.init(url:)))
        }
    }

    func add(_ template: AppTemplate, to id: UUID) {
        Task {
            let urls = await AppCatalog.apps(for: template)
            let added = store.addItems(urls, to: id)
            if added == 0 {
                Alerts.info("Nothing to add", "No \(template.name.lowercased()) were found that aren't already in this folder.")
            }
        }
    }

    func confirmDelete(_ folder: DockFolder) {
        let pinned = dock.isPinned(folder.id)
        let detail = pinned ? "It will also be removed from the Dock. The apps and files inside are not affected." :
            "The apps and files inside are not affected."
        guard Alerts.confirm("Delete “\(folder.name)”?", detail, action: "Delete", destructive: true) else { return }
        // Registered before the delete so that, undone, it runs after the folder is restored.
        if pinned { registerRepin(folder.id) }
        store.delete(folder.id)
    }

    /// Undoing the delete of a pinned folder puts it back in the Dock too, across repeated undo/redo.
    private func registerRepin(_ id: UUID) {
        store.undoManager.registerUndo(withTarget: self) { vm in
            if let folder = vm.store.folder(id) { try? vm.dock.pin([folder]) }
            vm.store.undoManager.registerUndo(withTarget: vm) { vm in vm.registerRepin(id) }
        }
    }

    func chooseFiles(into id: UUID) {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = true
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.prompt = "Add"
        NSApp.activate()
        if panel.runModal() == .OK { store.addItems(panel.urls, to: id) }
    }

    /// Copies the image into Application Support so the icon survives the original moving.
    func chooseIconImage(for id: UUID) -> Bool {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.prompt = "Use Image"
        guard panel.runModal() == .OK, let source = panel.url else { return false }
        do {
            try FileManager.default.createDirectory(at: AppPaths.images, withIntermediateDirectories: true)
            let dest = AppPaths.images.appendingPathComponent("\(id.uuidString)-\(UUID().uuidString.prefix(8)).\(source.pathExtension)")
            try FileManager.default.copyItem(at: source, to: dest)
            store.update(id) { $0.icon = .image(path: dest.path) }
            return true
        } catch {
            Alerts.error("The image could not be used", error)
            return false
        }
    }

    // MARK: Dock

    func isPinned(_ folder: DockFolder) -> Bool { dock.isPinned(folder.id) }

    func togglePin(_ folder: DockFolder) {
        if dock.isPinned(folder.id) {
            dock.unpin(folder)
        } else {
            do { try dock.pin([folder]) } catch { Alerts.error("“\(folder.name)” could not be added to the Dock", error) }
        }
    }

    func refreshDock() { dock.refreshDock(store.folders) }

    func revealInFinder(_ folder: DockFolder) {
        do {
            let bundle = try dock.sync(folder)
            NSWorkspace.shared.activateFileViewerSelecting([bundle])
        } catch {
            Alerts.error("The folder bundle could not be created", error)
        }
    }

    // MARK: Dock replacement

    private(set) var replacesSystemDock = UserDefaults.standard.bool(forKey: "ReplaceSystemDock")

    func toggleDockReplacement() {
        if replacesSystemDock {
            setDockReplacement(false)
            replacesSystemDock = false
            return
        }
        let detail = "PocketDock hides the macOS Dock and shows its own, with your folders, pinned apps and open apps. "
            + "Your Dock settings are saved. The macOS Dock comes back when you turn this off or quit PocketDock."
        if Alerts.confirm("Use PocketDock as your Dock?", detail, action: "Replace Dock") {
            setDockReplacement(true)
            replacesSystemDock = true
        }
    }

    // MARK: Smart folders

    /// A folder that fills and updates itself from `rule`.
    @discardableResult
    func newSmartFolder(_ rule: SmartRule, name: String) -> DockFolder {
        let folder = newFolder(name: name)
        store.update(folder.id) { $0.rule = rule }
        refreshSmartFolders()
        return folder
    }

    func setRule(_ rule: SmartRule?, for id: UUID) {
        store.update(id) { $0.rule = rule }
        if rule != nil { refreshSmartFolders() }
    }

    // MARK: Converting the Dock

    /// Suggested folders from the apps pinned in the Dock right now.
    func dockConversionPlan() async -> [DockConversion.Group] {
        let browsers = AppCatalog.browserIDs()
        let pinned = DockPinService().pinnedApps()
            .filter { $0.bundleID?.hasPrefix("com.pocketdock.folder.") != true }
            .map(\.url)
        return await Task.detached(priority: .userInitiated) {
            DockConversion.plan(pinned: pinned.compactMap(AppCatalog.info(for:)), browserIDs: browsers)
        }.value
    }

    /// Backs up the Dock, creates a folder per included group, and swaps each group's apps for its
    /// folder in the Dock. Returns where the backup went.
    func convertDock(_ groups: [DockConversion.Group]) throws -> URL {
        let pins = DockPinService()
        let backup = try pins.backup(to: AppPaths.dockBackups)
        var replacements: [(apps: [URL], bundle: URL, label: String, bundleID: String)] = []
        for group in groups where group.include && !group.apps.isEmpty {
            let folder = store.createFolder(name: uniqueName(group.name), items: group.apps.map(FolderItem.init(url:)))
            let bundle = try dock.sync(folder)
            replacements.append((group.apps, bundle, folder.name, DockHelperService.bundleID(for: folder.id)))
        }
        pins.applyConversion(replacements)
        dock.notePinsChanged()
        dockContentsChanged()
        // The macOS Dock only rereads its list on relaunch; PocketDock's own dock updates live.
        if !replacesSystemDock { pins.restartDock() }
        return backup
    }

    // MARK: Real folders in the dock

    /// Pins project directories (or any folders) to the dock's right-hand section.
    func addFoldersToDock() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = true
        panel.prompt = "Add to Dock"
        panel.message = "Choose folders to keep in the dock, like your project directories."
        NSApp.activate()
        guard panel.runModal() == .OK, !panel.urls.isEmpty else { return }
        let pins = DockPinService()
        panel.urls.forEach(pins.addOther)
        dockContentsChanged()
        // The macOS Dock only rereads its lists on relaunch.
        if !replacesSystemDock { pins.restartDock() }
    }

    func removeFolderFromDock(_ directory: URL) {
        let pins = DockPinService()
        guard pins.removeOther(directory) else { return }
        dockContentsChanged()
        if !replacesSystemDock { pins.restartDock() }
    }

    // MARK: Backup

    func exportLayout() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "PocketDock Folders.json"
        NSApp.activate()
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try store.exportData().write(to: url, options: .atomic)
        } catch {
            Alerts.error("Export failed", error)
        }
    }

    func importLayout() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.prompt = "Import"
        NSApp.activate()
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let imported = try store.importData(Data(contentsOf: url))
            guard !imported.isEmpty else { return }
            if Alerts.confirm("Imported \(imported.count) folder\(imported.count == 1 ? "" : "s")",
                              "Add them to the Dock now? The Dock will relaunch.", action: "Add to Dock") {
                try dock.pin(imported)
            }
        } catch {
            Alerts.error("Import failed", error)
        }
    }

    // MARK: Launch at login

    var launchAtLogin: Bool {
        SMAppService.mainApp.status == .enabled
    }

    func toggleLaunchAtLogin() {
        do {
            if launchAtLogin {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
            }
        } catch {
            Alerts.error("Launch at Login could not be changed", error)
        }
    }

    private func uniqueName(_ base: String) -> String {
        let names = Set(store.folders.map(\.name))
        guard names.contains(base) else { return base }
        var n = 2
        while names.contains("\(base) \(n)") { n += 1 }
        return "\(base) \(n)"
    }
}

@MainActor
enum Alerts {
    static func info(_ title: String, _ message: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        NSApp.activate()
        alert.runModal()
    }

    static func error(_ title: String, _ error: Error) {
        info(title, error.localizedDescription)
    }

    static func confirm(_ title: String, _ message: String, action: String, destructive: Bool = false) -> Bool {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        let button = alert.addButton(withTitle: action)
        button.hasDestructiveAction = destructive
        alert.addButton(withTitle: "Cancel")
        NSApp.activate()
        return alert.runModal() == .alertFirstButtonReturn
    }
}
