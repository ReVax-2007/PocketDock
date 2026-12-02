import Foundation

/// Everything the launcher searches: items from every PocketDock folder, then the contents of
/// each real folder pinned in the dock, without duplicates.
enum LauncherCatalog {
    static let id = UUID(uuidString: "00000000-0000-0000-0000-00000000DC0C")!

    static func folder(folders: [DockFolder], stacks: [DockFolder]) -> DockFolder {
        var seen = Set<String>()
        var launcher = DockFolder(name: "PocketDock")
        launcher.id = id
        launcher.grid = .fiveByFour
        launcher.items = (folders + stacks).flatMap(\.items).filter { seen.insert($0.location).inserted }
        return launcher
    }
}
