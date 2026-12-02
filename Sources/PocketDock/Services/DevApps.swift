import AppKit

/// Editors and terminals a project folder can be opened in. Only installed ones are offered.
struct DevApp: Identifiable, Hashable {
    let name: String
    let bundleID: String
    var id: String { bundleID }

    static let known: [DevApp] = [
        DevApp(name: "Visual Studio Code", bundleID: "com.microsoft.VSCode"),
        DevApp(name: "Cursor", bundleID: "com.todesktop.230313mzl4w4u92"),
        DevApp(name: "Zed", bundleID: "dev.zed.Zed"),
        DevApp(name: "Sublime Text", bundleID: "com.sublimetext.4"),
        DevApp(name: "IntelliJ IDEA", bundleID: "com.jetbrains.intellij"),
        DevApp(name: "IntelliJ IDEA CE", bundleID: "com.jetbrains.intellij.ce"),
        DevApp(name: "Rider", bundleID: "com.jetbrains.rider"),
        DevApp(name: "WebStorm", bundleID: "com.jetbrains.WebStorm"),
        DevApp(name: "PyCharm", bundleID: "com.jetbrains.pycharm"),
        DevApp(name: "Terminal", bundleID: "com.apple.Terminal"),
        DevApp(name: "iTerm", bundleID: "com.googlecode.iterm2"),
        DevApp(name: "Ghostty", bundleID: "com.mitchellh.ghostty"),
        DevApp(name: "Warp", bundleID: "dev.warp.Warp-Stable"),
    ]

    var appURL: URL? { NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) }

    static var installed: [DevApp] { known.filter { $0.appURL != nil } }

    static func with(bundleID: String?) -> DevApp? {
        bundleID.flatMap { id in known.first { $0.bundleID == id } }
    }

    func open(_ folder: URL) {
        guard let appURL else { NSSound.beep(); return }
        NSWorkspace.shared.open([folder], withApplicationAt: appURL, configuration: NSWorkspace.OpenConfiguration())
    }

    /// An "Open In" submenu listing installed editors and terminals, or nil if none are installed.
    @MainActor
    static func openInMenuItem(for folder: URL, after action: @escaping () -> Void = {}) -> NSMenuItem? {
        let apps = installed
        guard !apps.isEmpty else { return nil }
        let submenu = NSMenu()
        for app in apps {
            let item = ClosureMenuItem(app.name) {
                app.open(folder)
                action()
            }
            if let url = app.appURL {
                let icon = NSWorkspace.shared.icon(forFile: url.path)
                icon.size = NSSize(width: 16, height: 16)
                item.image = icon
            }
            submenu.addItem(item)
        }
        let parent = NSMenuItem(title: "Open In", action: nil, keyEquivalent: "")
        parent.submenu = submenu
        return parent
    }
}

extension URL {
    /// A real folder (not an app or other package).
    var isPlainDirectory: Bool {
        let values = try? resourceValues(forKeys: [.isDirectoryKey, .isPackageKey])
        return values?.isDirectory == true && values?.isPackage != true
    }
}
