import CoreServices
import Foundation

/// Calls back (debounced) when a watched file or folder changes, through FSEvents rather than
/// polling. FSEvents works from paths and never opens them, which matters: opening a cloud
/// folder (OneDrive, iCloud Drive) can block until its provider answers.
///
/// Folders report changes to themselves and their direct contents; files report changes to
/// themselves, including being replaced by an atomic save (as preference files are).
@MainActor
final class FileWatcher {
    private var stream: FSEventStreamRef?
    private var files: Set<String> = []
    private var folders: Set<String> = []
    private var pending: DispatchWorkItem?
    private let delay: TimeInterval
    private let onChange: () -> Void

    init(delay: TimeInterval = 0.25, onChange: @escaping () -> Void) {
        self.delay = delay
        self.onChange = onChange
    }

    /// Watches exactly these paths; restarts only when the set changes.
    func watch(files: [URL] = [], folders: [URL] = []) {
        let newFiles = Set(files.map(Self.realPath))
        let newFolders = Set(folders.map(Self.realPath))
        guard newFiles != self.files || newFolders != self.folders else { return }
        self.files = newFiles
        self.folders = newFolders
        restart()
    }

    func stop() {
        if let stream {
            FSEventStreamStop(stream)
            FSEventStreamInvalidate(stream)
            FSEventStreamRelease(stream)
        }
        stream = nil
        pending?.cancel()
    }

    var watchedPaths: Set<String> { files.union(folders) }

    private func restart() {
        stop()
        // Files are watched through their folder and filtered by name.
        let roots = Array(Set(files.map { ($0 as NSString).deletingLastPathComponent }).union(folders))
        guard !roots.isEmpty else { return }
        var context = FSEventStreamContext(version: 0, info: Unmanaged.passUnretained(self).toOpaque(),
                                           retain: nil, release: nil, copyDescription: nil)
        let flags = UInt32(kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagUseCFTypes | kFSEventStreamCreateFlagNoDefer)
        guard let stream = FSEventStreamCreate(nil, { _, info, count, paths, _, _ in
            guard let info else { return }
            let watcher = Unmanaged<FileWatcher>.fromOpaque(info).takeUnretainedValue()
            let changed = (unsafeBitCast(paths, to: NSArray.self) as? [String]) ?? []
            MainActor.assumeIsolated { watcher.received(Array(changed.prefix(count))) }
        }, &context, roots as CFArray, FSEventStreamEventId(kFSEventStreamEventIdSinceNow), 0.1, flags) else { return }
        FSEventStreamSetDispatchQueue(stream, .main)
        FSEventStreamStart(stream)
        self.stream = stream
    }

    private func received(_ paths: [String]) {
        guard paths.contains(where: matches) else { return }
        pending?.cancel()
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated { self?.onChange() }
        }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    private static func realPath(_ url: URL) -> String {
        normalize(url.standardizedFileURL.path)
    }

    /// FSEvents reports /private/var/… where Foundation says /var/…; compare without "/private",
    /// as text, so nothing on disk (possibly a slow cloud folder) is touched.
    static func normalize(_ path: String) -> String {
        for root in ["/private/var/", "/private/tmp/", "/private/etc/"] where path.hasPrefix(root) {
            return String(path.dropFirst("/private".count))
        }
        return path
    }

    /// The path itself, or something directly inside a watched folder.
    private func matches(_ path: String) -> Bool {
        let path = Self.normalize(path)
        if files.contains(path) || folders.contains(path) { return true }
        return folders.contains((path as NSString).deletingLastPathComponent)
    }

    deinit {
        // FSEvents keeps an unretained pointer to self; make sure it can't call back after deinit.
        if let stream {
            FSEventStreamStop(stream)
            FSEventStreamInvalidate(stream)
            FSEventStreamRelease(stream)
        }
    }
}
