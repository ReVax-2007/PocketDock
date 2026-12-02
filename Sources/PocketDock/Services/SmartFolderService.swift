import CoreServices
import Foundation

/// Keeps smart folders current: on launch, when apps are installed or removed (the Applications
/// folders change), and, for "recently used" folders, when an app is opened.
@MainActor
final class SmartFolderService {
    private let store: FolderStore
    private lazy var appsWatcher = FileWatcher(delay: 1.0) { [weak self] in self?.refresh() }
    private var usageRefresh: DispatchWorkItem?
    private var refreshing = false
    private var needsAnotherPass = false

    init(store: FolderStore) {
        self.store = store
    }

    func start() {
        let directories = AppCatalog.searchDirectories.map { URL(fileURLWithPath: $0, isDirectory: true) }
        appsWatcher.watch(folders: directories)
        refresh()
    }

    /// An app launched: "recently used" folders may need reordering. Coalesced, as launches come in bursts.
    func appUsageChanged() {
        guard store.folders.contains(where: { $0.rule?.dependsOnUsage == true }) else { return }
        usageRefresh?.cancel()
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated { self?.refresh() }
        }
        usageRefresh = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 2, execute: work)
    }

    /// Re-evaluates every smart folder, scanning apps off the main thread.
    func refresh() {
        let smart = store.folders.compactMap { folder in folder.rule.map { (folder.id, $0) } }
        guard !smart.isEmpty else { return }
        guard !refreshing else { needsAnotherPass = true; return }
        refreshing = true
        let browserIDs = AppCatalog.browserIDs()
        Task {
            let results = await Task.detached(priority: .utility) {
                let apps = AppCatalog.installedApps()
                return smart.map { id, rule in
                    (id, SmartRule.evaluate(rule, apps: apps, browserIDs: browserIDs, lastUsed: Self.lastUsed))
                }
            }.value
            apply(results)
            refreshing = false
            if needsAnotherPass {
                needsAnotherPass = false
                refresh()
            }
        }
    }

    /// Updates contents without adding undo steps: these changes come from the rule, not from you.
    private func apply(_ results: [(UUID, [URL])]) {
        store.withoutUndo {
            for (id, urls) in results {
                store.update(id) { folder in
                    guard folder.rule != nil else { return } // turned into a regular folder meanwhile
                    folder.items = SmartRule.items(for: urls, replacing: folder.items)
                }
            }
        }
    }

    /// When the app was last opened, from Spotlight's metadata.
    nonisolated static func lastUsed(_ url: URL) -> Date? {
        guard let item = MDItemCreateWithURL(nil, url as CFURL) else { return nil }
        return MDItemCopyAttribute(item, kMDItemLastUsedDate) as? Date
    }
}
