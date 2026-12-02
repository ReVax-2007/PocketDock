import AppKit

/// Brings the macOS Dock back if PocketDock dies while hiding it (crash, force quit, `kill`).
///
/// A normal quit restores the Dock in `applicationWillTerminate`, but a crash skips that. So while
/// the Dock is hidden, PocketDock runs a second copy of itself with `--restore-dock-after <pid>`.
/// That copy has no UI: it waits for the main process to exit, then restores the saved Dock
/// settings if that process still owned them (a normal quit already cleared them).
enum DockRestoreWatcher {
    static let flag = "--restore-dock-after"
    @MainActor private static var started = false

    /// Starts the watcher once per launch.
    @MainActor
    static func start() {
        guard !started, let executable = Bundle.main.executableURL else { return }
        let process = Process()
        process.executableURL = executable
        process.arguments = [flag, String(getpid())]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
            started = true
        } catch {
            NSLog("PocketDock: could not start the Dock restore watcher: \(error)")
        }
    }

    /// Entry point for the watcher process. Never returns.
    static func run(watching pid: pid_t) -> Never {
        let source = DispatchSource.makeProcessSource(identifier: pid, eventMask: .exit, queue: .main)
        source.setEventHandler { finish(pid) }
        source.resume()
        // The app may already be gone by the time this process starts.
        if kill(pid, 0) != 0 && errno == ESRCH { finish(pid) }
        dispatchMain()
    }

    private static func finish(_ pid: pid_t) -> Never {
        // Let a normal quit's own restore reach the preferences daemon first.
        Thread.sleep(forTimeInterval: 0.5)
        CFPreferencesAppSynchronize(Bundle.main.bundleIdentifier.map { $0 as CFString } ?? kCFPreferencesCurrentApplication)
        SystemDockHider().restore(ifOwnedBy: pid)
        exit(0)
    }
}
