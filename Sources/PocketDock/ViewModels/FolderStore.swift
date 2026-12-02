import Foundation
import Observation
import SwiftUI

/// Owns the folder list and its JSON file. Every mutation goes through here.
@MainActor @Observable
final class FolderStore {
    private(set) var folders: [DockFolder] = []
    /// Set when the saved file could not be read; it is moved aside, never overwritten.
    private(set) var loadError: String?
    /// Set while changes aren't reaching disk. Every later change retries; `retrySave()` retries now.
    private(set) var saveError: String?
    /// Called once when saving starts failing, so the app can alert even if no window is open.
    @ObservationIgnored var onSaveFailure: ((String) -> Void)?

    @ObservationIgnored var didChange: ((DockFolder) -> Void)?
    @ObservationIgnored var didRemove: ((DockFolder) -> Void)?
    @ObservationIgnored private let fileURL: URL

    /// One history for the editor window and every popover. Each undoable change records a
    /// snapshot of all folders; undo puts it back (and records the redo the same way).
    @ObservationIgnored let undoManager: UndoManager = {
        let manager = UndoManager()
        manager.levelsOfUndo = 50
        return manager
    }()
    @ObservationIgnored private var undoSuspended = false

    init(fileURL: URL = AppPaths.store) {
        self.fileURL = fileURL
        load()
    }

    func folder(_ id: UUID) -> DockFolder? {
        folders.first { $0.id == id }
    }

    func binding(_ id: UUID) -> Binding<DockFolder>? {
        guard let current = folder(id) else { return nil }
        return Binding(
            get: { [weak self] in self?.folder(id) ?? current },
            set: { [weak self] new in self?.update(id) { $0 = new } }
        )
    }

    @discardableResult
    func createFolder(name: String, items: [FolderItem] = []) -> DockFolder {
        let folder = DockFolder(name: name, items: items)
        registerBeforeChange(named: "New Folder")
        folders.append(folder)
        save()
        didChange?(folder)
        return folder
    }

    func update(_ id: UUID, _ change: (inout DockFolder) -> Void) {
        guard let index = folders.firstIndex(where: { $0.id == id }) else { return }
        var folder = folders[index]
        change(&folder)
        folder.id = id
        guard folder != folders[index] else { return }
        if let name = Self.undoName(from: folders[index], to: folder) {
            registerBeforeChange(named: name)
        }
        folders[index] = folder
        save()
        didChange?(folder)
    }

    func delete(_ id: UUID) {
        guard let index = folders.firstIndex(where: { $0.id == id }) else { return }
        registerBeforeChange(named: "Delete Folder")
        let removed = folders.remove(at: index)
        save()
        didRemove?(removed)
    }

    /// Adds URLs not already in the folder. Returns how many were added.
    @discardableResult
    func addItems(_ urls: [URL], to id: UUID, at position: Int? = nil) -> Int {
        addItems(urls.map(FolderItem.init(url:)), to: id, at: position)
    }

    @discardableResult
    func addItems(_ newItems: [FolderItem], to id: UUID, at position: Int? = nil) -> Int {
        var added = 0
        update(id) { folder in
            var known = Set(folder.items.map(\.location))
            let fresh = newItems.filter { known.insert($0.location).inserted }
            let index = min(position ?? folder.items.count, folder.items.count)
            folder.items.insert(contentsOf: fresh, at: index)
            added = fresh.count
        }
        return added
    }

    /// Moves `itemID` into the slot currently held by `targetID`.
    func moveItem(_ itemID: UUID, in folderID: UUID, to targetID: UUID) {
        update(folderID) { folder in
            guard let from = folder.items.firstIndex(where: { $0.id == itemID }),
                  let to = folder.items.firstIndex(where: { $0.id == targetID }),
                  from != to
            else { return }
            let item = folder.items.remove(at: from)
            folder.items.insert(item, at: to)
        }
    }

    func removeItem(_ itemID: UUID, from folderID: UUID) {
        update(folderID) { $0.items.removeAll { $0.id == itemID } }
    }

    // MARK: Backup

    func exportData() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(folders)
    }

    /// Replaces folders with matching IDs and appends the rest. Returns the imported folders.
    func importData(_ data: Data) throws -> [DockFolder] {
        let incoming = try JSONDecoder().decode([DockFolder].self, from: data)
        registerBeforeChange(named: "Import Layout")
        for folder in incoming {
            if let index = folders.firstIndex(where: { $0.id == folder.id }) {
                folders[index] = folder
            } else {
                folders.append(folder)
            }
        }
        save()
        incoming.forEach { didChange?($0) }
        return incoming
    }

    func retrySave() { save() }

    // MARK: Undo

    /// Runs changes that shouldn't each be an undo step, such as the reorders during one drag.
    /// The caller records a single step afterwards with `recordUndo(restoring:named:)`.
    func withoutUndo(_ changes: () -> Void) {
        undoSuspended = true
        defer { undoSuspended = false }
        changes()
    }

    /// Records one step back to `snapshot` (taken before a batch of `withoutUndo` changes), if anything changed.
    func recordUndo(restoring snapshot: [DockFolder], named name: String) {
        guard snapshot != folders else { return }
        register(snapshot, named: name)
    }

    /// Called just before a change, with the folders as they are now.
    private func registerBeforeChange(named name: String) {
        guard !undoSuspended else { return }
        register(folders, named: name)
    }

    private func register(_ snapshot: [DockFolder], named name: String) {
        undoManager.registerUndo(withTarget: self) { store in store.restore(snapshot, named: name) }
        undoManager.setActionName(name)
    }

    private func restore(_ snapshot: [DockFolder], named name: String) {
        let current = folders
        register(current, named: name) // registered while undoing, so it becomes the redo
        folders = snapshot
        save()
        let kept = Set(snapshot.map(\.id))
        current.filter { !kept.contains($0.id) }.forEach { didRemove?($0) }
        snapshot.filter { folder in current.first { $0.id == folder.id } != folder }.forEach { didChange?($0) }
    }

    /// Renames are left to the text field's own undo, which works per edit rather than per letter.
    private static func undoName(from old: DockFolder, to new: DockFolder) -> String? {
        let oldIDs = old.items.map(\.id), newIDs = new.items.map(\.id)
        if oldIDs != newIDs {
            if newIDs.count < oldIDs.count { return oldIDs.count - newIDs.count == 1 ? "Remove Item" : "Remove Items" }
            if newIDs.count > oldIDs.count { return "Add Items" }
            return "Move Item"
        }
        if old.icon != new.icon { return "Change Icon" }
        if old.tint != new.tint { return "Change Tint" }
        if old.grid != new.grid { return "Change Grid" }
        if old.items != new.items { return "Edit Item" }
        return nil
    }

    // MARK: Persistence

    /// The previous good save, kept next to the main file (`folders.json.bak`).
    var backupURL: URL { fileURL.appendingPathExtension("bak") }

    private func load() {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return }
        do {
            folders = try Self.decode(fileURL)
        } catch {
            let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
            let aside = fileURL.deletingPathExtension().appendingPathExtension("unreadable-\(stamp).json")
            try? FileManager.default.moveItem(at: fileURL, to: aside)
            if let backup = try? Self.decode(backupURL) {
                folders = backup
                loadError = "Your saved folders could not be read, so PocketDock restored the backup from before your last change. "
                    + "The unreadable file was kept at \(aside.path)."
                save()
            } else {
                loadError = "Your saved folders could not be read. The file was kept at \(aside.path)."
            }
        }
    }

    private static func decode(_ url: URL) throws -> [DockFolder] {
        try JSONDecoder().decode([DockFolder].self, from: Data(contentsOf: url))
    }

    private func save() {
        let fm = FileManager.default
        do {
            try fm.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            let data = try exportData()
            // Keep the last good file before replacing it; a failed backup must not block the save.
            if fm.fileExists(atPath: fileURL.path) {
                try? fm.removeItem(at: backupURL)
                try? fm.copyItem(at: fileURL, to: backupURL)
            }
            try data.write(to: fileURL, options: .atomic)
            saveError = nil
        } catch {
            NSLog("PocketDock: saving folders failed: \(error)")
            let firstFailure = saveError == nil
            let message = "Your folder changes couldn't be saved: \(error.localizedDescription)"
            saveError = message
            if firstFailure { onSaveFailure?(message) }
        }
    }
}
