import AppKit
import CoreServices
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private let store = FolderStore()
    private lazy var dock = DockHelperService(isFolderRunning: { RunningApps.shared.isRunning($0) },
                                              iconExtras: { LinkIconStore.shared.signature(for: $0) },
                                              folderLookup: { [unowned self] in self.store.folder($0) })
    private lazy var vm = FoldersViewModel(store: store, dock: dock)
    private lazy var popover: PopoverController = {
        let controller = PopoverController(store: store) { [unowned self] in self.showEditor($0) }
        controller.stackPrefs = { [unowned self] in self.stackSettings.prefs(for: $0) }
        controller.openStackSettings = { [unowned self] in self.showStackSettings($0) }
        controller.onClose = { [unowned self] in self.dockBar.tick() }
        return controller
    }()
    private let stackSettings = StackSettingsStore()
    private let hotKey = HotKeyService()
    private lazy var smartFolders = SmartFolderService(store: store)
    private var stackWindow: NSWindow?
    private var convertWindow: NSWindow?
    private var statusMenu: StatusMenuController?
    private var editorWindow: NSWindow?
    private let editorSelection = EditorSelection()
    private let systemDock = SystemDockHider()
    private let dockSettings = DockBarSettings()
    private var settingsWindow: NSWindow?
    private lazy var dockBar: DockBarController = {
        let controller = DockBarController(model: dockBarModel)
        controller.isPopoverOpen = { [unowned self] in self.popover.isOpen }
        return controller
    }()
    private lazy var dockBarModel: DockBarModel = {
        let model = DockBarModel(store: store, dock: dock, settings: dockSettings, stackSettings: stackSettings)
        model.showStackSettings = { [unowned self] in self.showStackSettings($0) }
        model.addFoldersToDock = { [unowned self] in self.vm.addFoldersToDock() }
        model.openFolder = { [unowned self] in self.popover.toggle($0, anchor: $1) }
        model.openStack = { [unowned self] in self.popover.toggleStack($0, anchor: $1) }
        model.editFolder = { [unowned self] in self.showEditor($0) }
        model.showSettings = { [unowned self] in self.showDockSettings() }
        model.turnOff = { [unowned self] in self.vm.toggleDockReplacement() }
        return model
    }()
    private static let replaceDockKey = "ReplaceSystemDock"

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        NSApp.mainMenu = Self.makeMainMenu()
        LSRegisterURL(Bundle.main.bundleURL as CFURL, true)

        store.didChange = { [unowned self] in self.dock.scheduleSync($0.id) }
        store.didRemove = { [unowned self] in self.dock.remove($0.id) }
        // Deferred so the alert never interrupts the drag or edit that triggered the save.
        store.onSaveFailure = { message in
            DispatchQueue.main.async {
                Alerts.info("Folder changes aren't being saved",
                            message + "\n\nPocketDock retries with every change. Use Try Again in the editor or the menu bar once the problem is fixed.")
            }
        }
        vm.showEditor = { [unowned self] in self.showEditor($0) }
        vm.setDockReplacement = { [unowned self] in self.setDockReplacement($0) }
        vm.showDockSettings = { [unowned self] in self.showDockSettings() }
        vm.dockContentsChanged = { [unowned self] in self.dockBarModel.refresh() }
        vm.showConvertDock = { [unowned self] in self.showConvertDock() }
        // A link's site icon arriving changes how its folder's Dock icon looks.
        LinkIconStore.shared.onLoaded = { [unowned self] host in
            for folder in self.store.folders where folder.items.prefix(9).contains(where: { LinkIconStore.host(of: $0) == host }) {
                self.dock.scheduleSync(folder.id)
            }
        }
        dockSettings.onChange = { [unowned self] in
            self.dockBar.settingsChanged()
            self.hotKey.register(self.dockSettings.launcherShortcut)
            self.registerFolderShortcuts()
        }
        hotKey.onPress = { [unowned self] in self.openLauncher() }
        hotKey.register(dockSettings.launcherShortcut)
        registerFolderShortcuts()
        dock.syncAll(store.folders)
        // Folder icons carry a running dot; re-render when an app inside one launches or quits.
        RunningApps.shared.onChange = { [unowned self] in
            self.store.folders.forEach { self.dock.scheduleSync($0.id) }
            self.smartFolders.appUsageChanged()
        }
        smartFolders.start()
        vm.refreshSmartFolders = { [unowned self] in self.smartFolders.refresh() }

        if UserDefaults.standard.bool(forKey: Self.replaceDockKey) {
            setDockReplacement(true)
        } else if systemDock.isHiding {
            systemDock.restore() // left hidden by a crash or force quit
        }

        statusMenu = StatusMenuController(vm: vm) { [unowned self] id, anchor in
            self.popover.toggle(id, anchor: anchor)
        }
        statusMenu?.openLauncher = { [unowned self] in self.openLauncher() }
        statusMenu?.launcherShortcut = { [unowned self] in self.dockSettings.launcherShortcut }
        if store.folders.isEmpty || store.loadError != nil || Self.launchedByUser {
            showEditor(nil)
        }
    }

    /// True for Spotlight, Finder or Launchpad launches. Dock-folder clicks arrive as a URL
    /// event and login launches carry the login-item flag; both stay in the menu bar.
    private static var launchedByUser: Bool {
        guard let event = NSAppleEventManager.shared().currentAppleEvent,
              event.eventID == kAEOpenApplication
        else { return false }
        return event.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue != keyAELaunchedAsLogInItem
    }

    /// pocketdock://open/<folder-id> from a Dock helper, pocketdock://edit/<folder-id> to edit,
    /// pocketdock://settings for Dock Settings.
    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls where url.scheme == "pocketdock" {
            if url.host() == "settings" {
                showDockSettings()
                continue
            }
            guard let id = UUID(uuidString: url.lastPathComponent) else { continue }
            switch url.host() {
            case "open": popover.toggle(id, anchor: .dockClick())
            case "edit": showEditor(id)
            default: break
            }
        }
    }

    /// The macOS Dock comes back whenever PocketDock isn't running.
    func applicationWillTerminate(_ notification: Notification) {
        if systemDock.isHiding { systemDock.restore() }
    }

    // MARK: Dock replacement

    private func setDockReplacement(_ on: Bool) {
        UserDefaults.standard.set(on, forKey: Self.replaceDockKey)
        if on {
            systemDock.hide()
            DockRestoreWatcher.start()
            dockBar.show()
            hotKey.registerDockFocus(true) { [unowned self] in self.dockBar.focusWithKeyboard() }
        } else {
            hotKey.registerDockFocus(false) {}
            dockBar.hide()
            systemDock.restore()
        }
    }

    func showDockSettings() {
        if settingsWindow == nil {
            let host = NSHostingController(rootView: DockSettingsView(settings: dockSettings, vm: vm))
            let window = NSWindow(contentViewController: host)
            window.title = "Dock Settings"
            window.styleMask = [.titled, .closable]
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.center()
            settingsWindow = window
        }
        bringForward(settingsWindow)
    }

    /// A fresh review each time, so it reflects the Dock as it is now.
    func showConvertDock() {
        let view = ConvertDockView(vm: vm) { [unowned self] in self.convertWindow?.close() }
        let window = NSWindow(contentViewController: NSHostingController(rootView: view))
        window.title = "Convert Your Dock"
        window.styleMask = [.titled, .closable]
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.center()
        convertWindow?.close()
        convertWindow = window
        bringForward(window)
    }

    /// Rebuilt on every press so it reflects the latest folders and folder contents.
    /// ⌃⌥1–9 (by default) open folders 1–9 in the editor's sidebar order, centred like the
    /// launcher; pressing the same shortcut again closes it.
    private func registerFolderShortcuts() {
        hotKey.register(dockSettings.folderShortcuts) { [unowned self] index in
            guard store.folders.indices.contains(index) else { NSSound.beep(); return }
            popover.toggle(store.folders[index].id, anchor: PopoverAnchor(point: NSEvent.mouseLocation, edge: .center))
        }
    }

    /// Opens at once with your folders' items, then adds pinned-folder contents and every
    /// installed app once they've been read in the background (folders can be large or
    /// cloud-backed; scanning apps reads a couple of hundred bundles).
    private func openLauncher() {
        popover.toggleLauncher(LauncherCatalog.folder(folders: store.folders, stacks: []))
        guard popover.isLauncherOpen else { return }
        let entries = DockPinService().pinnedOthers().map { ($0, stackSettings.prefs(for: $0)) }
        Task {
            async let stacks = StackLoader.loadFolders(entries)
            async let apps = Task.detached(priority: .userInitiated) {
                AppCatalog.installedApps()
                    .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
                    .map(\.url)
            }.value
            popover.updateLauncher(LauncherCatalog.folder(folders: store.folders, stacks: await stacks, apps: await apps))
        }
    }

    /// Settings for a real directory in the dock; one window, retargeted to whichever folder was asked for.
    func showStackSettings(_ directory: URL) {
        let view = StackSettingsView(directory: directory, store: stackSettings) { [unowned self] in
            self.vm.removeFolderFromDock(directory)
            self.stackWindow?.close()
        }
        if let window = stackWindow, let host = window.contentViewController as? NSHostingController<StackSettingsView> {
            host.rootView = view
        } else {
            let window = NSWindow(contentViewController: NSHostingController(rootView: view))
            window.styleMask = [.titled, .closable]
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.center()
            stackWindow = window
        }
        stackWindow?.title = "\(FileManager.default.displayName(atPath: directory.path)) Settings"
        bringForward(stackWindow)
    }

    /// Menu-bar apps aren't frontmost, and a request from the dock's menu or a popover isn't
    /// enough for macOS to activate them, so the window is ordered front explicitly as well.
    /// A window left on another desktop would otherwise open there, out of sight.
    private func bringForward(_ window: NSWindow?) {
        guard let window else { return }
        // Follow the user to the desktop (Space) they're on instead of switching back to the old one.
        window.collectionBehavior.insert(.moveToActiveSpace)
        NSApp.setActivationPolicy(.regular)
        window.orderFrontRegardless()
        window.makeKey()
        NSApp.activate()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showEditor(nil)
        return false
    }

    // MARK: Editor window

    /// The editor gives PocketDock a Dock icon and menu bar while open; closing it returns to menu-bar-only.
    func showEditor(_ id: UUID?) {
        if let id {
            editorSelection.folderID = id
        } else if editorSelection.folderID.flatMap(store.folder) == nil {
            editorSelection.folderID = store.folders.first?.id
        }
        if editorWindow == nil {
            let host = NSHostingController(rootView: EditorView(vm: vm, selection: editorSelection, dockSettings: dockSettings))
            host.sceneBridgingOptions = [.toolbars, .title]
            let window = NSWindow(contentViewController: host)
            window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
            window.title = "PocketDock"
            window.toolbarStyle = .unified
            window.setContentSize(NSSize(width: 880, height: 620))
            window.minSize = NSSize(width: 700, height: 480)
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.center()
            window.setFrameAutosaveName("PocketDockEditor")
            editorWindow = window
        }
        bringForward(editorWindow)
    }

    /// The editor shares the folder history with the popovers, so ⌘Z there undoes either.
    func windowWillReturnUndoManager(_ window: NSWindow) -> UndoManager? {
        window === editorWindow ? store.undoManager : nil
    }

    /// Back to menu-bar-only once neither the editor nor Dock Settings is open.
    func windowWillClose(_ notification: Notification) {
        let closing = notification.object as? NSWindow
        let stillOpen = [editorWindow, settingsWindow, stackWindow, convertWindow].contains { $0 != nil && $0 !== closing && $0!.isVisible }
        if !stillOpen { NSApp.setActivationPolicy(.accessory) }
    }

    // MARK: Main menu

    /// Needed for ⌘C/⌘V/⌘Z in text fields and ⌘W/⌘Q while the editor is frontmost.
    private static func makeMainMenu() -> NSMenu {
        let main = NSMenu()

        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "About PocketDock", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Hide PocketDock", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        appMenu.addItem(withTitle: "Quit PocketDock", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        main.addItem(submenu: appMenu, title: "PocketDock")

        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        edit.addItem(.separator())
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        main.addItem(submenu: edit, title: "Edit")

        let window = NSMenu(title: "Window")
        window.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        window.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        main.addItem(submenu: window, title: "Window")
        NSApp.windowsMenu = window
        return main
    }
}

private extension NSMenu {
    func addItem(submenu: NSMenu, title: String) {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.submenu = submenu
        addItem(item)
    }
}
