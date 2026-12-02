import AppKit

/// Smart folder templates built by scanning the installed applications.
struct AppTemplate: Identifiable, Hashable {
    let id: String
    let name: String
    let symbol: String

    static let all: [AppTemplate] = [
        AppTemplate(id: "browsers", name: "Browsers", symbol: "globe"),
        AppTemplate(id: "adobe", name: "Adobe Suite", symbol: "paintbrush.pointed"),
        AppTemplate(id: "developer", name: "Developer Tools", symbol: "hammer"),
        AppTemplate(id: "utilities", name: "Utilities", symbol: "wrench.and.screwdriver"),
        AppTemplate(id: "productivity", name: "Productivity", symbol: "checklist"),
        AppTemplate(id: "design", name: "Design & Photo", symbol: "photo.on.rectangle"),
        AppTemplate(id: "media", name: "Music & Video", symbol: "play.rectangle"),
        AppTemplate(id: "social", name: "Communication", symbol: "bubble.left.and.bubble.right"),
        AppTemplate(id: "games", name: "Games", symbol: "gamecontroller"),
    ]
}

enum AppCatalog {
    struct AppInfo: Sendable {
        let url: URL
        let name: String
        let bundleID: String
        let category: String
    }

    static let searchDirectories = [
        "/Applications", "/Applications/Utilities",
        "/System/Applications", "/System/Applications/Utilities",
        NSHomeDirectory() + "/Applications",
    ]

    /// Developer apps that often omit `LSApplicationCategoryType`.
    private static let developerIDs: Set<String> = [
        "com.apple.Terminal", "com.apple.dt.Xcode", "com.apple.dt.Instruments", "com.googlecode.iterm2",
        "com.microsoft.VSCode", "com.microsoft.VSCodeInsiders", "dev.zed.Zed", "dev.warp.Warp-Stable",
        "com.todesktop.230313mzl4w4u92", "com.sublimetext.4", "com.panic.Nova", "com.docker.docker",
        "com.postmanlabs.mac", "com.github.GitHubClient", "com.tinyapp.TablePlus", "com.github.atom",
        "com.apple.ScriptEditor2", "com.charlesproxy.charles", "com.axosoft.gitkraken", "com.fournova.Tower3",
    ]

    /// Returns matching app URLs sorted by name. Runs off the main thread.
    /// Apps registered to open web links, which is how browsers are recognised.
    @MainActor
    static func browserIDs() -> Set<String> {
        let probe = URL(string: "https://example.com")!
        return Set(NSWorkspace.shared.urlsForApplications(toOpen: probe).compactMap { Bundle(url: $0)?.bundleIdentifier })
    }

    static func info(for url: URL) -> AppInfo? {
        guard url.pathExtension == "app", let bundle = Bundle(url: url) else { return nil }
        let name = FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
        return AppInfo(url: url, name: name,
                       bundleID: bundle.bundleIdentifier ?? "",
                       category: bundle.object(forInfoDictionaryKey: "LSApplicationCategoryType") as? String ?? "")
    }

    static func apps(for template: AppTemplate) async -> [URL] {
        let browserIDs = await MainActor.run { Self.browserIDs() }
        return await Task.detached(priority: .userInitiated) {
            installedApps()
                .filter { matches($0, template: template, browserIDs: browserIDs) }
                .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
                .map(\.url)
        }.value
    }

    static func installedApps() -> [AppInfo] {
        let fm = FileManager.default
        var seen = Set<String>()
        var result: [AppInfo] = []

        func consider(_ url: URL) {
            guard url.pathExtension == "app", seen.insert(url.resolvingSymlinksInPath().path).inserted,
                  let info = info(for: url), !info.name.localizedCaseInsensitiveContains("uninstall") else { return }
            result.append(info)
        }

        for directory in searchDirectories {
            let children = (try? fm.contentsOfDirectory(at: URL(fileURLWithPath: directory), includingPropertiesForKeys: [.isDirectoryKey])) ?? []
            for child in children {
                if child.pathExtension == "app" {
                    consider(child)
                } else if (try? child.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true,
                          child.lastPathComponent != "Utilities" {
                    // Suites like "Adobe Photoshop 2025/" keep the app one level down.
                    let nested = (try? fm.contentsOfDirectory(at: child, includingPropertiesForKeys: nil)) ?? []
                    nested.forEach(consider)
                }
            }
        }
        return result
    }

    static func matches(_ app: AppInfo, template: AppTemplate, browserIDs: Set<String>) -> Bool {
        let category = app.category
        switch template.id {
        case "browsers":
            return browserIDs.contains(app.bundleID)
        case "adobe":
            return app.bundleID.hasPrefix("com.adobe.") && !app.name.localizedCaseInsensitiveContains("helper")
        case "developer":
            return category == "public.app-category.developer-tools"
                || developerIDs.contains(app.bundleID)
                || app.bundleID.hasPrefix("com.jetbrains.")
        case "utilities":
            return category == "public.app-category.utilities" || app.url.path.contains("/Utilities/")
        case "productivity":
            return category == "public.app-category.productivity" || category == "public.app-category.business"
        case "design":
            return category == "public.app-category.graphics-design" || category == "public.app-category.photography"
        case "media":
            return ["public.app-category.music", "public.app-category.video", "public.app-category.entertainment"].contains(category)
        case "social":
            return category == "public.app-category.social-networking"
        case "games":
            return category.hasPrefix("public.app-category.") && category.hasSuffix("games")
        default:
            return false
        }
    }
}
