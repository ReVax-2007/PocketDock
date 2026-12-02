import AppKit
import Observation

/// Running apps that show in the Dock, kept current from workspace notifications.
@MainActor @Observable
final class RunningApps {
    static let shared = RunningApps()

    /// In launch order, like the Dock's running section.
    private(set) var apps: [NSRunningApplication] = []
    private(set) var paths: Set<String> = []
    /// Called after every change, for work that isn't driven by SwiftUI observation.
    @ObservationIgnored var onChange: (() -> Void)?
    @ObservationIgnored private var observers: [NSObjectProtocol] = []

    private init() {
        refresh()
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { RunningApps.shared.refresh() }
            })
        }
    }

    func isRunning(_ item: FolderItem) -> Bool {
        item.kind == .app && paths.contains(Self.normalized(item.location))
    }

    func isRunning(_ folder: DockFolder) -> Bool {
        folder.items.contains(where: isRunning)
    }

    func app(at path: String) -> NSRunningApplication? {
        let target = Self.normalized(path)
        return apps.first { $0.bundleURL.map { Self.normalized($0.path) } == target }
    }

    private func refresh() {
        apps = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }
        paths = Set(apps.compactMap { $0.bundleURL.map { Self.normalized($0.path) } })
        onChange?()
    }

    /// /Applications/Safari.app is a symlink to the real bundle; compare real paths.
    static func normalized(_ path: String) -> String {
        URL(fileURLWithPath: path).resolvingSymlinksInPath().standardizedFileURL.path
    }
}
