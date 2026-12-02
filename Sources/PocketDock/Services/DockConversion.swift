import Foundation

/// Turns the apps pinned in the Dock into suggested PocketDock folders, by the same categories
/// the folder templates use. Apps that don't share a category with another pinned app stay put.
enum DockConversion {
    struct Group: Identifiable, Equatable {
        let id: String
        var name: String
        let symbol: String
        var apps: [URL]
        var include = true
    }

    /// Groups of two or more pinned apps, in template order. Each app joins the first template it matches.
    static func plan(pinned: [AppCatalog.AppInfo], browserIDs: Set<String>) -> [Group] {
        var groups: [Group] = []
        var placed = Set<String>()
        for template in AppTemplate.all {
            let apps = pinned.filter { app in
                !placed.contains(app.url.path) && AppCatalog.matches(app, template: template, browserIDs: browserIDs)
            }
            guard apps.count >= 2 else { continue }
            apps.forEach { placed.insert($0.url.path) }
            groups.append(Group(id: template.id, name: template.name, symbol: template.symbol, apps: apps.map(\.url)))
        }
        return groups
    }

    /// The Dock's pinned list with each group's apps replaced by one folder tile where the group's
    /// first app was. Everything else keeps its place.
    static func converted(_ entries: [[String: Any]], replacing groups: [(apps: [URL], folder: [String: Any])],
                          path: ([String: Any]) -> String?) -> [[String: Any]] {
        var firstOfGroup: [String: [String: Any]] = [:]
        var absorbed = Set<String>()
        for group in groups {
            let paths = group.apps.map { $0.standardizedFileURL.path }
            // The folder takes the slot of whichever of its apps comes first in the Dock.
            if let first = entries.compactMap(path).first(where: paths.contains) { firstOfGroup[first] = group.folder }
            absorbed.formUnion(paths)
        }
        return entries.compactMap { entry in
            guard let entryPath = path(entry), absorbed.contains(entryPath) else { return entry }
            return firstOfGroup[entryPath]
        }
    }
}
