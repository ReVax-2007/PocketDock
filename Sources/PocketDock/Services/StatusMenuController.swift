import AppKit

/// The menu bar item: open, edit and pin folders, create from templates, back up, launch at login.
@MainActor
final class StatusMenuController: NSObject, NSMenuDelegate {
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let vm: FoldersViewModel
    private let openPopover: (UUID, PopoverAnchor) -> Void
    var openLauncher: () -> Void = {}
    var launcherShortcut: () -> LauncherShortcut = { .off }

    init(vm: FoldersViewModel, openPopover: @escaping (UUID, PopoverAnchor) -> Void) {
        self.vm = vm
        self.openPopover = openPopover
        super.init()
        statusItem.button?.image = Self.menuBarGlyph()
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()

        // Folder edits and dock changes share one history; offered here because PocketDock is
        // usually not the active app, so ⌘Z wouldn't reach it.
        let undo = vm.store.undoManager
        if undo.canUndo {
            menu.addItem(ClosureMenuItem(undo.undoMenuItemTitle) { undo.undo() })
        }
        if undo.canRedo {
            menu.addItem(ClosureMenuItem(undo.redoMenuItemTitle) { undo.redo() })
        }
        if undo.canUndo || undo.canRedo { menu.addItem(.separator()) }

        if vm.store.saveError != nil {
            let warning = ClosureMenuItem("Folder Changes Not Saved — Try Again") { [vm] in vm.store.retrySave() }
            warning.image = NSImage(systemSymbolName: "exclamationmark.octagon.fill", accessibilityDescription: "Warning")
            menu.addItem(warning)
            menu.addItem(.separator())
        }

        if vm.store.folders.isEmpty {
            let empty = NSMenuItem(title: "No Folders Yet", action: nil, keyEquivalent: "")
            empty.isEnabled = false
            menu.addItem(empty)
        }
        for folder in vm.store.folders {
            let item = NSMenuItem(title: folder.name, action: nil, keyEquivalent: "")
            item.image = IconCompositor.render(folder, pixels: 64).map { NSImage(cgImage: $0, size: NSSize(width: 18, height: 18)) }
            item.submenu = folderMenu(folder)
            menu.addItem(item)
        }

        menu.addItem(.separator())
        let shortcut = launcherShortcut()
        let search = ClosureMenuItem(shortcut == .off ? "Search Folders" : "Search Folders  \(shortcut.title)") { [weak self] in
            self?.openLauncher()
        }
        menu.addItem(search)
        menu.addItem(ClosureMenuItem("New Folder", keyEquivalent: "n") { [vm] in vm.newFolder() })
        let templates = NSMenuItem(title: "New Folder from Installed Apps", action: nil, keyEquivalent: "")
        let templateMenu = NSMenu()
        for template in AppTemplate.all {
            let entry = ClosureMenuItem(template.name) { [vm] in vm.newFolder(from: template) }
            entry.image = NSImage(systemSymbolName: template.symbol, accessibilityDescription: nil)
            templateMenu.addItem(entry)
        }
        templates.submenu = templateMenu
        menu.addItem(templates)
        menu.addItem(ClosureMenuItem("Edit Folders…", keyEquivalent: ",") { [vm] in vm.showEditor(nil) })

        menu.addItem(.separator())
        if vm.dock.needsDockRefresh {
            menu.addItem(ClosureMenuItem("Update Dock Names") { [vm] in vm.refreshDock() })
        }
        menu.addItem(ClosureMenuItem("Use PocketDock as Dock", state: vm.replacesSystemDock ? .on : .off) { [vm] in vm.toggleDockReplacement() })
        menu.addItem(ClosureMenuItem("Convert My Dock…") { [vm] in vm.showConvertDock() })
        menu.addItem(ClosureMenuItem("Add Folder to Dock…") { [vm] in vm.addFoldersToDock() })
        menu.addItem(ClosureMenuItem("Dock Settings…") { [vm] in vm.showDockSettings() })
        menu.addItem(ClosureMenuItem("Export Layout…") { [vm] in vm.exportLayout() })
        menu.addItem(ClosureMenuItem("Import Layout…") { [vm] in vm.importLayout() })
        menu.addItem(ClosureMenuItem("Launch at Login", state: vm.launchAtLogin ? .on : .off) { [vm] in vm.toggleLaunchAtLogin() })

        menu.addItem(.separator())
        menu.addItem(ClosureMenuItem("Quit PocketDock", keyEquivalent: "q") { NSApp.terminate(nil) })
    }

    /// The app icon reduced to a template glyph: a 2×2 folder resting on a Dock shelf.
    private static func menuBarGlyph() -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: true) { _ in
            NSColor.black.setFill()
            let tile: CGFloat = 4.6, gap: CGFloat = 1.6, left: CGFloat = 4.4, top: CGFloat = 1.6
            for row in 0..<2 {
                for column in 0..<2 {
                    let rect = NSRect(x: left + CGFloat(column) * (tile + gap), y: top + CGFloat(row) * (tile + gap),
                                      width: tile, height: tile)
                    NSBezierPath(roundedRect: rect, xRadius: 1.4, yRadius: 1.4).fill()
                }
            }
            NSBezierPath(roundedRect: NSRect(x: 1.5, y: 14, width: 15, height: 2.4), xRadius: 1.2, yRadius: 1.2).fill()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "PocketDock"
        return image
    }

    private func folderMenu(_ folder: DockFolder) -> NSMenu {
        let menu = NSMenu()
        menu.addItem(ClosureMenuItem("Open") { [weak self] in
            guard let self, let frame = self.statusItem.button?.window?.frame else { return }
            self.openPopover(folder.id, PopoverAnchor(point: NSPoint(x: frame.midX, y: frame.minY), edge: .top))
        })
        menu.addItem(ClosureMenuItem("Edit…") { [vm] in vm.showEditor(folder.id) })
        menu.addItem(ClosureMenuItem(vm.isPinned(folder) ? "Remove from Dock" : "Add to Dock") { [vm] in vm.togglePin(folder) })
        menu.addItem(.separator())
        menu.addItem(ClosureMenuItem("Delete…") { [vm] in vm.confirmDelete(folder) })
        return menu
    }
}
