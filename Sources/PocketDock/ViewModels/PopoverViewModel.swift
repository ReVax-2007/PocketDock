import AppKit
import Observation
import SwiftUI

/// State for one open folder popover: filter, keyboard selection, paging and drag.
@MainActor @Observable
final class PopoverViewModel {
    let folderID: UUID
    @ObservationIgnored let store: FolderStore

    var query = ""
    var selection = 0
    var page: Int? = 0
    /// Selection is only drawn once the keyboard is in use or a filter is active.
    var keyboardActive = false
    var draggingID: UUID?
    /// Git branch and state for repository folders in view, keyed by path. Filled in after opening.
    var repoStatuses: [String: RepoStatus] = [:]
    /// Opens folder items in this editor or terminal instead of Finder (a stack's "Open folders with").
    @ObservationIgnored var openFoldersWith: DevApp?
    /// "Removed X", shown with an Undo button for a few seconds after a removal.
    var undoNotice: String?
    @ObservationIgnored private var dragSnapshot: [DockFolder]?
    @ObservationIgnored private var noticeTask: Task<Void, Never>?

    @ObservationIgnored var onDismiss: () -> Void = {}
    @ObservationIgnored var onEdit: () -> Void = {}
    @ObservationIgnored var onQuickLook: (URL) -> Void = { _ in }
    /// Stacks only: opens the directory in Finder.
    @ObservationIgnored var onReveal: (() -> Void)?
    /// A Dock stack (Downloads, OneDrive…): a read-only snapshot of a real directory.
    /// Replaced while open when the directory changes, so a new download appears right away.
    var stack: DockFolder?

    /// The grid actually shown, sized to the contents when the popover opens: three apps in a
    /// 5×4 folder get one row of three, not a mostly empty panel. Larger folders page.
    let columns: Int
    let rows: Int
    var perPage: Int { columns * rows }

    init(folderID: UUID, store: FolderStore, stack: DockFolder? = nil) {
        self.folderID = folderID
        self.store = store
        self.stack = stack
        let folder = stack ?? store.folder(folderID)
        let grid = folder?.grid ?? .threeByThree
        let count = max(1, folder?.items.count ?? 0)
        let columns = min(grid.columns, count)
        self.columns = columns
        rows = min(grid.rows, (count + columns - 1) / columns)
    }

    var folder: DockFolder? { stack ?? store.folder(folderID) }
    var isStack: Bool { stack != nil }
    /// Stacks mirror a real folder and smart folders follow their rule, so neither is edited here.
    var isReadOnly: Bool { isStack || folder?.rule != nil }
    var isFiltering: Bool { !query.trimmingCharacters(in: .whitespaces).isEmpty }
    var showsSelection: Bool { keyboardActive || isFiltering }

    /// Prefix matches first, then substring matches, each in folder order.
    var visibleItems: [FolderItem] {
        let items = folder?.items ?? []
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return items }
        let matches = items.filter { $0.name.localizedCaseInsensitiveContains(q) || $0.location.localizedCaseInsensitiveContains(q) }
        let prefixed = matches.filter { $0.name.lowercased().hasPrefix(q.lowercased()) }
        return prefixed + matches.filter { !$0.name.lowercased().hasPrefix(q.lowercased()) }
    }

    var pages: [[FolderItem]] {
        let items = visibleItems
        let size = perPage
        return stride(from: 0, to: items.count, by: size).map { Array(items[$0..<min($0 + size, items.count)]) }
    }

    func queryChanged() {
        selection = 0
        page = 0
    }

    // MARK: Actions

    func launch(_ item: FolderItem) {
        guard let url = item.url, item.isAvailable else {
            NSSound.beep()
            return
        }
        if let app = openFoldersWith, item.kind != .web, url.isPlainDirectory {
            app.open(url)
        } else {
            NSWorkspace.shared.open(url)
        }
        onDismiss()
    }

    /// Looks up git state for the folder items, off the main thread; the popover shows it when ready.
    func loadRepoStatuses() {
        let folders = (folder?.items ?? []).compactMap { item -> URL? in
            guard item.kind == .file, let url = item.url, url.isPlainDirectory else { return nil }
            return url
        }
        guard !folders.isEmpty else { return }
        Task { [weak self] in
            let statuses = await GitStatus.statuses(for: folders)
            withAnimation(.easeOut(duration: 0.2)) { self?.repoStatuses = statuses }
        }
    }

    func quickLook(_ item: FolderItem) {
        guard item.kind != .web, item.isAvailable, let url = item.url else {
            NSSound.beep()
            return
        }
        onQuickLook(url)
    }

    func revealInFinder(_ item: FolderItem) {
        guard let url = item.url, item.kind != .web else { return }
        NSWorkspace.shared.activateFileViewerSelecting([url])
        onDismiss()
    }

    func remove(_ item: FolderItem) {
        guard !isReadOnly else { return }
        withAnimation(.spring(response: 0.32, dampingFraction: 0.8)) {
            store.removeItem(item.id, from: folderID)
        }
        showUndoNotice("Removed \(item.name)")
    }

    func dragStarted(_ item: FolderItem) {
        draggingID = item.id
        dragSnapshot = store.folders
    }

    /// Live reorders while dragging; the whole drag becomes one undo step in `dragEnded`.
    func dragMoved(_ itemID: UUID, to targetID: UUID) {
        store.withoutUndo { store.moveItem(itemID, in: folderID, to: targetID) }
    }

    func dragEnded(_ item: FolderItem, outsidePopover: Bool) {
        draggingID = nil
        let removed = outsidePopover && !isReadOnly
        if removed {
            withAnimation(.spring(response: 0.32, dampingFraction: 0.8)) {
                store.withoutUndo { store.removeItem(item.id, from: folderID) }
            }
        }
        if let snapshot = dragSnapshot {
            store.recordUndo(restoring: snapshot, named: removed ? "Remove Item" : "Move Item")
        }
        dragSnapshot = nil
        if removed { showUndoNotice("Removed \(item.name)") }
    }

    func undo() {
        guard store.undoManager.canUndo else { NSSound.beep(); return }
        withAnimation(.spring(response: 0.32, dampingFraction: 0.8)) { store.undoManager.undo() }
        undoNotice = nil
    }

    func redo() {
        guard store.undoManager.canRedo else { NSSound.beep(); return }
        withAnimation(.spring(response: 0.32, dampingFraction: 0.8)) { store.undoManager.redo() }
    }

    private func showUndoNotice(_ text: String) {
        undoNotice = text
        noticeTask?.cancel()
        noticeTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(5))
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.2)) { self?.undoNotice = nil }
        }
    }

    // MARK: Keyboard

    /// Called by the panel before the search field sees the event. Returns true when handled.
    func handleKey(_ event: NSEvent) -> Bool {
        if event.modifierFlags.contains(.command) {
            if event.charactersIgnoringModifiers == "," { onEdit(); return true }
            if event.charactersIgnoringModifiers == "w" { onDismiss(); return true }
            // While filtering, ⌘Z belongs to the search field's text.
            if event.charactersIgnoringModifiers?.lowercased() == "z", !isFiltering, !isStack {
                event.modifierFlags.contains(.shift) ? redo() : undo()
                return true
            }
            return false
        }
        let items = visibleItems
        switch event.keyCode {
        case 53: // Esc
            if isFiltering { query = ""; queryChanged() } else { onDismiss() }
            return true
        case 36, 76: // Return, Enter
            if showsSelection, items.indices.contains(selection) { launch(items[selection]) } else { NSSound.beep() }
            return true
        case 123: moveSelection(by: -1, count: items.count); return true
        case 124: moveSelection(by: 1, count: items.count); return true
        case 125: moveSelection(by: columns, count: items.count); return true
        case 126: moveSelection(by: -columns, count: items.count); return true
        case 49 where !isFiltering: // Space
            if items.indices.contains(selection) { quickLook(items[selection]) }
            return true
        default:
            return false
        }
    }

    private func moveSelection(by delta: Int, count: Int) {
        guard count > 0 else { return }
        if !keyboardActive {
            keyboardActive = true
            return
        }
        selection = max(0, min(count - 1, selection + delta))
        let target = selection / perPage
        if target != page {
            withAnimation(.spring(response: 0.4, dampingFraction: 0.86)) { page = target }
        }
    }
}
