import AppKit
import LinkPresentation
import Observation

/// Real website icons for link items, fetched with LinkPresentation (which asks only the site
/// itself, never a third-party icon service) and cached on disk, one PNG per host.
@MainActor @Observable
final class LinkIconStore {
    static let shared = LinkIconStore()

    private(set) var icons: [String: NSImage] = [:]
    /// Called after an icon arrives, so generated Dock folder icons can be re-rendered.
    @ObservationIgnored var onLoaded: ((String) -> Void)?
    @ObservationIgnored private var requested: Set<String> = []
    @ObservationIgnored private let directory: URL
    @ObservationIgnored private let fetch: (URL) async -> NSImage?

    init(directory: URL = AppPaths.support.appendingPathComponent("Link Icons", isDirectory: true),
         fetch: @escaping (URL) async -> NSImage? = LinkIconStore.fetchIcon) {
        self.directory = directory
        self.fetch = fetch
    }

    static func host(of item: FolderItem) -> String? {
        guard item.kind == .web, let host = item.url?.host(percentEncoded: false)?.lowercased(), !host.isEmpty else { return nil }
        return host
    }

    /// The icon if it's ready; otherwise starts loading it (disk first, then the site) and returns nil.
    /// Safe to call while drawing: the result arrives later through observation.
    func icon(for item: FolderItem) -> NSImage? {
        guard let host = Self.host(of: item) else { return nil }
        if let icon = icons[host] { return icon }
        if let url = item.url, requested.insert(host).inserted {
            Task { await load(host: host, from: url) }
        }
        return nil
    }

    /// Changes when a folder's link icons become available, so its Dock icon is regenerated.
    func signature(for folder: DockFolder) -> String {
        folder.items.prefix(9).compactMap(Self.host).filter { icons[$0] != nil }.sorted().joined(separator: ",")
    }

    private func load(host: String, from url: URL) async {
        let file = directory.appendingPathComponent("\(host).png")
        var image = NSImage(contentsOf: file)
        if image == nil, let fetched = await fetch(url) {
            image = fetched
            save(fetched, to: file)
        }
        // A failure isn't retried until the next launch (`requested` keeps the host).
        guard let image else { return }
        icons[host] = image
        onLoaded?(host)
    }

    private func save(_ image: NSImage, to file: URL) {
        guard let tiff = image.tiffRepresentation, let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:])
        else { return }
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try? png.write(to: file, options: .atomic)
    }

    /// The site's own icon (apple-touch-icon or favicon), or nil within about ten seconds.
    static func fetchIcon(_ url: URL) async -> NSImage? {
        let provider = LPMetadataProvider()
        provider.timeout = 10
        guard let metadata = try? await provider.startFetchingMetadata(for: url),
              let iconProvider = metadata.iconProvider,
              iconProvider.canLoadObject(ofClass: NSImage.self)
        else { return nil }
        return await withCheckedContinuation { continuation in
            iconProvider.loadObject(ofClass: NSImage.self) { image, _ in
                continuation.resume(returning: image as? NSImage)
            }
        }
    }
}
