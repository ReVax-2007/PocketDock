import AppKit

// Crash guard for the hidden macOS Dock: runs without UI and exits when the watched app does.
if let flag = CommandLine.arguments.firstIndex(of: DockRestoreWatcher.flag), flag + 1 < CommandLine.arguments.count,
   let pid = pid_t(CommandLine.arguments[flag + 1]) {
    DockRestoreWatcher.run(watching: pid)
}

let app = NSApplication.shared

// Build-time hook used by scripts/build-app.sh to render the app's own icon.
if let flag = CommandLine.arguments.firstIndex(of: "--write-app-icon"), flag + 1 < CommandLine.arguments.count {
    let url = URL(fileURLWithPath: CommandLine.arguments[flag + 1])
    do {
        try MainActor.assumeIsolated { try IconCompositor.writeAppIcon(to: url) }
        exit(0)
    } catch {
        FileHandle.standardError.write(Data("Writing app icon failed: \(error)\n".utf8))
        exit(1)
    }
}

let delegate = MainActor.assumeIsolated { AppDelegate() }
app.delegate = delegate
app.run()
