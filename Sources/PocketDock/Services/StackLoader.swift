import CryptoKit
import Foundation

/// Builds a read-only folder from a directory's contents, ordered by the directory's stack preferences.
enum StackLoader {
    static let limit = 200

    static func folder(for directory: URL, prefs: StackPreferences = StackPreferences()) -> DockFolder {
        let keys: Set<URLResourceKey> = [.addedToDirectoryDateKey, .contentModificationDateKey, .isDirectoryKey,
                                         .isPackageKey, .localizedTypeDescriptionKey]
        let children = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: Array(keys),
                                                                     options: [.skipsHiddenFiles])) ?? []
        struct Entry {
            let url: URL
            let name: String
            let added: Date
            let modified: Date
            let kind: String
            let isFolder: Bool
        }
        let entries = children.map { url -> Entry in
            let values = try? url.resourceValues(forKeys: keys)
            let modified = values?.contentModificationDate ?? .distantPast
            return Entry(url: url,
                         name: FileManager.default.displayName(atPath: url.path),
                         added: values?.addedToDirectoryDate ?? modified,
                         modified: modified,
                         kind: values?.localizedTypeDescription ?? "",
                         isFolder: values?.isDirectory == true && values?.isPackage != true)
        }
        func ordered(_ a: Entry, _ b: Entry) -> Bool {
            if prefs.foldersFirst, a.isFolder != b.isFolder { return a.isFolder }
            switch prefs.sort {
            case .dateAdded: return a.added > b.added
            case .dateModified: return a.modified > b.modified
            case .name: return a.name.localizedStandardCompare(b.name) == .orderedAscending
            case .kind:
                let byKind = a.kind.localizedStandardCompare(b.kind)
                return byKind == .orderedSame ? a.name.localizedStandardCompare(b.name) == .orderedAscending : byKind == .orderedAscending
            }
        }

        var folder = DockFolder(name: FileManager.default.displayName(atPath: directory.path))
        folder.id = stableID(for: directory)
        folder.items = entries.sorted(by: ordered).prefix(limit).map { FolderItem(url: $0.url) }
        folder.grid = prefs.grid
        folder.tint = prefs.tint
        return folder
    }

    /// Off the main thread: listing a large or cloud-backed folder (OneDrive, iCloud Drive) can take
    /// a while, and must never freeze the dock or the popover.
    static func load(_ directory: URL, prefs: StackPreferences) async -> DockFolder {
        await Task.detached(priority: .userInitiated) { folder(for: directory, prefs: prefs) }.value
    }

    /// The pinned folders among `entries` (files are skipped), each loaded off the main thread.
    static func loadFolders(_ entries: [(URL, StackPreferences)]) async -> [DockFolder] {
        await Task.detached(priority: .userInitiated) {
            entries.compactMap { url, prefs in
                (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true ? folder(for: url, prefs: prefs) : nil
            }
        }.value
    }

    /// The same directory always maps to the same ID, so clicking its tile again closes it.
    static func stableID(for directory: URL) -> UUID {
        let digest = Array(SHA256.hash(data: Data(directory.standardizedFileURL.path.utf8)))
        return UUID(uuid: (digest[0], digest[1], digest[2], digest[3], digest[4], digest[5], digest[6], digest[7],
                           digest[8], digest[9], digest[10], digest[11], digest[12], digest[13], digest[14], digest[15]))
    }
}
