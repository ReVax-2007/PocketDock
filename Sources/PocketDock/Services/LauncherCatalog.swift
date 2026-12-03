import Foundation

/// Everything the launcher searches: items from every PocketDock folder, the contents of each
/// real folder pinned in the dock, then every other installed app, without duplicates.
enum LauncherCatalog {
    static let id = UUID(uuidString: "00000000-0000-0000-0000-00000000DC0C")!

    static func folder(folders: [DockFolder], stacks: [DockFolder], apps: [URL] = []) -> DockFolder {
        var seen = Set<String>()
        var launcher = DockFolder(name: "PocketDock")
        launcher.id = id
        launcher.grid = .fiveByFour
        let collected = (folders + stacks).flatMap(\.items) + apps.map(FolderItem.init(url:))
        // Apps compare by real path, so /Applications/Safari.app (a link) and the app it points
        // to count as one.
        launcher.items = collected.filter { seen.insert(key(for: $0)).inserted }
        return launcher
    }

    private static func key(for item: FolderItem) -> String {
        item.kind == .app ? URL(fileURLWithPath: item.location).resolvingSymlinksInPath().path : item.location
    }
}
