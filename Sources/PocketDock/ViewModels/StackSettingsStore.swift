import Foundation
import Observation

/// How a real directory in the dock (Downloads, OneDrive, a project folder) is shown.
struct StackPreferences: Codable, Equatable {
    enum Sort: String, Codable, CaseIterable, Identifiable {
        case dateAdded, dateModified, name, kind
        var id: String { rawValue }
        var title: String {
            switch self {
            case .dateAdded: "Date Added"
            case .dateModified: "Date Modified"
            case .name: "Name"
            case .kind: "Kind"
            }
        }
    }

    enum Display: String, Codable, CaseIterable, Identifiable {
        /// The Finder folder icon.
        case folder
        /// A PocketDock-style tile previewing the first items inside.
        case preview
        var id: String { rawValue }
        var title: String { self == .folder ? "Folder" : "Contents Preview" }
    }

    var sort: Sort = .dateAdded
    var foldersFirst = false
    var grid: GridSize = .fiveByFour
    var display: Display = .folder
    var tint: RGBAColor?
    /// Bundle ID of the editor or terminal that opens subfolders on click; nil opens them in Finder.
    var openFoldersWith: String?

    init(sort: Sort = .dateAdded, foldersFirst: Bool = false, grid: GridSize = .fiveByFour,
         display: Display = .folder, tint: RGBAColor? = nil, openFoldersWith: String? = nil) {
        self.sort = sort
        self.foldersFirst = foldersFirst
        self.grid = grid
        self.display = display
        self.tint = tint
        self.openFoldersWith = openFoldersWith
    }

    /// Settings saved before an option existed keep the rest instead of failing to decode.
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        sort = try values.decodeIfPresent(Sort.self, forKey: .sort) ?? .dateAdded
        foldersFirst = try values.decodeIfPresent(Bool.self, forKey: .foldersFirst) ?? false
        grid = try values.decodeIfPresent(GridSize.self, forKey: .grid) ?? .fiveByFour
        display = try values.decodeIfPresent(Display.self, forKey: .display) ?? .folder
        tint = try values.decodeIfPresent(RGBAColor.self, forKey: .tint)
        openFoldersWith = try values.decodeIfPresent(String.self, forKey: .openFoldersWith)
    }

    /// Project directories read best alphabetically with subfolders first; everything else newest first.
    static func defaults(for directory: URL) -> StackPreferences {
        let downloads = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
        if directory.standardizedFileURL == downloads?.standardizedFileURL { return StackPreferences() }
        return StackPreferences(sort: .name, foldersFirst: true)
    }
}

/// Per-directory stack preferences, keyed by path and saved in PocketDock's defaults.
@MainActor @Observable
final class StackSettingsStore {
    private(set) var all: [String: StackPreferences]
    @ObservationIgnored private let defaults: UserDefaults
    private static let key = "StackPreferences"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let data = defaults.data(forKey: Self.key),
           let saved = try? JSONDecoder().decode([String: StackPreferences].self, from: data) {
            all = saved
        } else {
            all = [:]
        }
    }

    func prefs(for directory: URL) -> StackPreferences {
        all[directory.standardizedFileURL.path] ?? StackPreferences.defaults(for: directory)
    }

    func update(_ directory: URL, _ change: (inout StackPreferences) -> Void) {
        var next = prefs(for: directory)
        change(&next)
        all[directory.standardizedFileURL.path] = next
        if let data = try? JSONEncoder().encode(all) { defaults.set(data, forKey: Self.key) }
    }
}
