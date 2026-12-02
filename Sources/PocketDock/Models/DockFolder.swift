import AppKit
import CryptoKit
import SwiftUI

struct DockFolder: Codable, Identifiable, Hashable {
    var id = UUID()
    var name: String
    var items: [FolderItem] = []
    var grid: GridSize = .threeByThree
    var tint: RGBAColor?
    var icon: FolderIcon = .grid
    /// Set for smart folders, whose items PocketDock keeps up to date. Optional, so folders saved
    /// before smart folders existed still load.
    var rule: SmartRule?

    /// Stable across launches; changes only when the generated Dock icon would look different.
    var iconSignature: String {
        struct Key: Encodable { let renderer: Int; let icon: FolderIcon; let tint: RGBAColor?; let items: [String] }
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        // Bump `renderer` when FolderIconView's drawing changes so existing icons regenerate.
        let key = Key(renderer: 2, icon: icon, tint: tint, items: items.prefix(9).map(\.location))
        let data = (try? encoder.encode(key)) ?? Data()
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}

enum GridSize: String, Codable, CaseIterable, Identifiable {
    case threeByThree = "3x3"
    case fourByThree = "4x3"
    case fourByFour = "4x4"
    case fiveByFour = "5x4"

    var id: String { rawValue }
    var columns: Int { Int(rawValue.prefix(1))! }
    var rows: Int { Int(rawValue.suffix(1))! }
    var perPage: Int { columns * rows }
    var label: String { "\(columns) × \(rows)" }
}

enum FolderIcon: Codable, Hashable {
    case grid
    case symbol(String)
    case emoji(String)
    case image(path: String)
}

struct FolderItem: Codable, Identifiable, Hashable {
    enum Kind: String, Codable { case app, file, web }

    var id = UUID()
    var kind: Kind
    var name: String
    /// A file path for apps and files, an absolute URL string for links.
    var location: String

    init(url: URL) {
        if url.isFileURL {
            let path = url.standardizedFileURL.path
            kind = url.pathExtension.lowercased() == "app" ? .app : .file
            var display = FileManager.default.displayName(atPath: path)
            if kind == .app, display.hasSuffix(".app") { display = String(display.dropLast(4)) }
            name = display
            location = path
        } else {
            kind = .web
            name = url.host(percentEncoded: false) ?? url.absoluteString
            location = url.absoluteString
        }
    }

    /// Accepts "example.com" or a full http(s) URL; nil for anything without a host.
    static func link(from text: String) -> FolderItem? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let candidate = trimmed.contains("://") ? trimmed : "https://\(trimmed)"
        guard let url = URL(string: candidate),
              let scheme = url.scheme?.lowercased(), ["http", "https"].contains(scheme),
              let host = url.host(), !host.isEmpty
        else { return nil }
        return FolderItem(url: url)
    }

    var url: URL? {
        kind == .web ? URL(string: location) : URL(fileURLWithPath: location)
    }

    var isAvailable: Bool {
        kind == .web || FileManager.default.fileExists(atPath: location)
    }
}

struct RGBAColor: Codable, Hashable {
    var red: Double
    var green: Double
    var blue: Double
    var alpha: Double = 1

    init(red: Double, green: Double, blue: Double, alpha: Double = 1) {
        self.red = red; self.green = green; self.blue = blue; self.alpha = alpha
    }

    init?(_ color: Color) {
        guard let c = NSColor(color).usingColorSpace(.sRGB) else { return nil }
        self.init(red: c.redComponent, green: c.greenComponent, blue: c.blueComponent, alpha: c.alphaComponent)
    }

    var color: Color { Color(.sRGB, red: red, green: green, blue: blue, opacity: alpha) }
    var luminance: Double { 0.2126 * red + 0.7152 * green + 0.0722 * blue }

    func mixed(with other: RGBAColor, _ amount: Double) -> RGBAColor {
        RGBAColor(red: red + (other.red - red) * amount,
                  green: green + (other.green - green) * amount,
                  blue: blue + (other.blue - blue) * amount,
                  alpha: alpha)
    }

    static let white = RGBAColor(red: 1, green: 1, blue: 1)
    static let black = RGBAColor(red: 0, green: 0, blue: 0)
    /// Untinted folders render as frosted light glass.
    static let neutral = RGBAColor(red: 0.87, green: 0.89, blue: 0.92)

    static let presets: [RGBAColor] = [
        RGBAColor(red: 0.36, green: 0.39, blue: 0.44), // graphite
        RGBAColor(red: 0.16, green: 0.47, blue: 0.96), // blue
        RGBAColor(red: 0.00, green: 0.62, blue: 0.66), // teal
        RGBAColor(red: 0.20, green: 0.68, blue: 0.35), // green
        RGBAColor(red: 0.97, green: 0.74, blue: 0.14), // yellow
        RGBAColor(red: 0.97, green: 0.51, blue: 0.13), // orange
        RGBAColor(red: 0.92, green: 0.27, blue: 0.27), // red
        RGBAColor(red: 0.94, green: 0.36, blue: 0.58), // pink
    ]
}

enum AppPaths {
    static let support = FileManager.default
        .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("PocketDock", isDirectory: true)
    static let folders = support.appendingPathComponent("Folders", isDirectory: true)
    static let images = support.appendingPathComponent("Images", isDirectory: true)
    static let store = support.appendingPathComponent("folders.json")
    static let dockBackups = support.appendingPathComponent("Dock Backups", isDirectory: true)
}
