import AppKit
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

/// Renders `FolderIconView` offscreen and packs it into an `.icns`.
@MainActor
enum IconCompositor {
    /// The `.iconset` reps: (pixels, scale). ImageIO only keeps 64 px and 1024 px as @2x reps tagged 144 DPI.
    static let icnsReps: [(pixels: Int, scale: Int)] = [
        (16, 1), (32, 2), (32, 1), (64, 2), (128, 1), (256, 2), (256, 1), (512, 2), (512, 1), (1024, 2),
    ]

    static func render(_ folder: DockFolder, pixels: Int = 1024, running: Bool = false) -> CGImage? {
        let view = FolderIconView(folder: folder, size: CGFloat(pixels), running: running)
            .environment(\.colorScheme, .light)
        let renderer = ImageRenderer(content: view)
        renderer.scale = 1
        renderer.isOpaque = false
        return renderer.cgImage
    }

    static func writeICNS(for folder: DockFolder, running: Bool = false, to url: URL) throws {
        guard let master = render(folder, running: running) else {
            throw CocoaError(.fileWriteUnknown, userInfo: [NSLocalizedDescriptionKey: "Rendering the icon for \(folder.name) failed."])
        }
        try writeICNS(master, to: url)
    }

    /// Writes every standard size so the Dock never upscales a small rep.
    static func writeICNS(_ image: CGImage, to url: URL) throws {
        let temp = url.deletingLastPathComponent().appendingPathComponent(".\(UUID().uuidString).icns")
        guard let destination = CGImageDestinationCreateWithURL(temp as CFURL, UTType.icns.identifier as CFString, icnsReps.count, nil) else {
            throw CocoaError(.fileWriteUnknown)
        }
        for rep in icnsReps {
            guard let scaled = scaled(image, to: rep.pixels) else { throw CocoaError(.fileWriteUnknown) }
            let dpi = 72 * rep.scale
            let properties = [kCGImagePropertyDPIWidth: dpi, kCGImagePropertyDPIHeight: dpi] as CFDictionary
            CGImageDestinationAddImage(destination, scaled, properties)
        }
        guard CGImageDestinationFinalize(destination) else {
            try? FileManager.default.removeItem(at: temp)
            throw CocoaError(.fileWriteUnknown, userInfo: [NSLocalizedDescriptionKey: "Writing \(url.lastPathComponent) failed."])
        }
        if FileManager.default.fileExists(atPath: url.path) {
            _ = try FileManager.default.replaceItemAt(url, withItemAt: temp)
        } else {
            try FileManager.default.moveItem(at: temp, to: url)
        }
    }

    /// PocketDock's own icon, written by `scripts/build-app.sh`.
    static func writeAppIcon(to url: URL) throws {
        let renderer = ImageRenderer(content: AppIconView(size: 1024))
        renderer.scale = 1
        renderer.isOpaque = false
        guard let image = renderer.cgImage else { throw CocoaError(.fileWriteUnknown) }
        try writeICNS(image, to: url)
    }

    private static func scaled(_ image: CGImage, to side: Int) -> CGImage? {
        if image.width == side && image.height == side { return image }
        guard let context = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
        return context.makeImage()
    }
}
