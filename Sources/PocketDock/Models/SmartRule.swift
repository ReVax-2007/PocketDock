import Foundation

/// What a smart folder contains. Its items are recomputed from installed apps, never edited by hand.
enum SmartRule: Codable, Hashable {
    /// Apps in one of the template categories (Browsers, Developer Tools…).
    case category(templateID: String)
    /// Apps whose name or bundle ID contains the text, such as "Adobe" or "JetBrains".
    case nameContains(String)
    /// The most recently opened apps, newest first.
    case recentlyUsed(count: Int)

    var summary: String {
        switch self {
        case .category(let id):
            return "All \(AppTemplate.all.first { $0.id == id }?.name ?? "matching apps")"
        case .nameContains(let text):
            return text.isEmpty ? "Apps whose name contains…" : "Apps whose name contains “\(text)”"
        case .recentlyUsed(let count):
            return "Your \(count) most recently used apps"
        }
    }

    /// Recently used folders change as apps open; the others only when apps are installed or removed.
    var dependsOnUsage: Bool {
        if case .recentlyUsed = self { return true }
        return false
    }

    /// The apps the rule selects, in display order: by name, or newest first for recently used.
    static func evaluate(_ rule: SmartRule, apps: [AppCatalog.AppInfo], browserIDs: Set<String>,
                         lastUsed: (URL) -> Date?) -> [URL] {
        let byName = { (a: AppCatalog.AppInfo, b: AppCatalog.AppInfo) in
            a.name.localizedStandardCompare(b.name) == .orderedAscending
        }
        switch rule {
        case .category(let id):
            guard let template = AppTemplate.all.first(where: { $0.id == id }) else { return [] }
            return apps.filter { AppCatalog.matches($0, template: template, browserIDs: browserIDs) }.sorted(by: byName).map(\.url)
        case .nameContains(let text):
            let query = text.trimmingCharacters(in: .whitespaces)
            guard !query.isEmpty else { return [] }
            return apps.filter { $0.name.localizedCaseInsensitiveContains(query) || $0.bundleID.localizedCaseInsensitiveContains(query) }
                .sorted(by: byName).map(\.url)
        case .recentlyUsed(let count):
            return apps.compactMap { app in lastUsed(app.url).map { (app.url, $0) } }
                .sorted { $0.1 > $1.1 }
                .prefix(max(1, count))
                .map(\.0)
        }
    }

    /// Updated items that keep each existing item's identity, so nothing flickers in an open popover.
    static func items(for urls: [URL], replacing current: [FolderItem]) -> [FolderItem] {
        let existing = Dictionary(current.map { ($0.location, $0) }, uniquingKeysWith: { first, _ in first })
        return urls.map { url in existing[url.standardizedFileURL.path] ?? FolderItem(url: url) }
    }
}
