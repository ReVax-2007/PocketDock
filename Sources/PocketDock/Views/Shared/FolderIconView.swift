import AppKit
import SwiftUI

/// The folder's Dock icon. Rendered live in the editor and offscreen by `IconCompositor`.
/// Geometry follows the macOS icon grid: an 824 pt squircle centred on a 1024 pt canvas.
struct FolderIconView: View {
    let folder: DockFolder
    let size: CGFloat
    /// Draws a Dock-style running dot under the squircle, for the static Dock icon.
    var running = false

    private var base: RGBAColor { folder.tint ?? .neutral }
    private var foreground: Color { base.luminance > 0.62 ? Color(white: 0.26) : .white }

    var body: some View {
        let side = size * 824 / 1024
        let shape = RoundedRectangle(cornerRadius: side * 0.2237, style: .continuous)

        ZStack {
            shape.fill(LinearGradient(colors: [base.mixed(with: .white, 0.22).color,
                                               base.mixed(with: .black, 0.10).color],
                                      startPoint: .top, endPoint: .bottom))
            // Frosted sheen across the upper half.
            shape.fill(LinearGradient(colors: [.white.opacity(0.30), .white.opacity(0)],
                                      startPoint: .top, endPoint: .center))
            content(side: side)
        }
        .frame(width: side, height: side)
        .clipShape(shape)
        .overlay(shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.6), .white.opacity(0.08)],
                                                   startPoint: .top, endPoint: .bottom),
                                    lineWidth: max(0.5, side * 0.008)))
        .shadow(color: .black.opacity(0.24), radius: side * 0.02, y: side * 0.014)
        .frame(width: size, height: size)
        .overlay(alignment: .bottom) {
            if running {
                // Dark dot with a light ring so it reads on both light and dark Docks.
                Circle()
                    .fill(Color(white: 0.18).opacity(0.85))
                    .overlay(Circle().strokeBorder(.white.opacity(0.75), lineWidth: size * 0.006))
                    .frame(width: size * 0.05, height: size * 0.05)
                    .padding(.bottom, size * 0.012)
            }
        }
    }

    @ViewBuilder
    private func content(side: CGFloat) -> some View {
        switch folder.icon {
        case .grid:
            grid(side: side)
        case .symbol(let name):
            Image(systemName: NSImage(systemSymbolName: name, accessibilityDescription: nil) == nil ? "square.grid.2x2.fill" : name)
                .resizable()
                .scaledToFit()
                .fontWeight(.semibold)
                .foregroundStyle(foreground)
                .shadow(color: .black.opacity(0.15), radius: side * 0.01, y: side * 0.008)
                .frame(width: side * 0.5, height: side * 0.5)
        case .emoji(let emoji):
            Text(emoji.isEmpty ? "📁" : emoji)
                .font(.system(size: side * 0.52))
        case .image(let path):
            if let image = NSImage(contentsOfFile: path) {
                Image(nsImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(width: side, height: side)
            } else {
                grid(side: side)
            }
        }
    }

    /// 2×2 for up to four items, otherwise 3×3 showing the first nine.
    private func grid(side: CGFloat) -> some View {
        let items = Array(folder.items.prefix(9))
        let columns = items.count <= 4 ? 2 : 3
        let padding = side * (columns == 2 ? 0.14 : 0.105)
        let gap = side * (columns == 2 ? 0.06 : 0.04)
        let cell = (side - padding * 2 - gap * CGFloat(columns - 1)) / CGFloat(columns)

        return Group {
            if items.isEmpty {
                Image(systemName: "square.grid.2x2")
                    .resizable()
                    .scaledToFit()
                    .foregroundStyle(foreground.opacity(0.55))
                    .frame(width: side * 0.42, height: side * 0.42)
            } else {
                VStack(spacing: gap) {
                    ForEach(0..<columns, id: \.self) { row in
                        HStack(spacing: gap) {
                            ForEach(0..<columns, id: \.self) { column in
                                let index = row * columns + column
                                if index < items.count {
                                    ItemIconView(item: items[index]).frame(width: cell, height: cell)
                                } else {
                                    Color.clear.frame(width: cell, height: cell)
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}

/// An item's icon: the Finder icon for apps and files; for links, the site's own icon on a white
/// tile once it has loaded, a globe until then.
struct ItemIconView: View {
    let item: FolderItem

    var body: some View {
        if item.kind == .web {
            GeometryReader { geo in
                let side = geo.size.width
                let tile = RoundedRectangle(cornerRadius: side * 0.82 * 0.2237, style: .continuous)
                tile
                    .fill(LinearGradient(colors: [.white, Color(white: 0.93)], startPoint: .top, endPoint: .bottom))
                    .overlay { linkArtwork(side: side) }
                    .clipShape(tile)
                    .shadow(color: .black.opacity(0.18), radius: side * 0.02, y: side * 0.015)
                    .padding(side * 0.09) // matches the transparent margin inside app icons
            }
            .aspectRatio(1, contentMode: .fit)
            .animation(.easeOut(duration: 0.2), value: LinkIconStore.shared.icon(for: item) != nil)
        } else {
            Image(nsImage: IconProvider.shared.icon(for: item))
                .resizable()
                .interpolation(.high)
                .scaledToFit()
        }
    }
}

extension ItemIconView {
    /// Large icons (apple-touch-icon, about 180 px) fill the tile like an app icon; small favicons
    /// sit centred so they aren't blown up into a blur.
    @ViewBuilder
    fileprivate func linkArtwork(side: CGFloat) -> some View {
        if let icon = LinkIconStore.shared.icon(for: item) {
            let pixels = icon.representations.map(\.pixelsWide).max() ?? Int(icon.size.width)
            Image(nsImage: icon)
                .resizable()
                .interpolation(.high)
                .scaledToFit()
                .padding(pixels >= 96 ? 0 : side * 0.2)
        } else {
            Image(systemName: "globe")
                .resizable()
                .scaledToFit()
                .fontWeight(.medium)
                .foregroundStyle(Color(red: 0.16, green: 0.47, blue: 0.96))
                .padding(side * 0.18)
        }
    }
}

@MainActor
final class IconProvider {
    static let shared = IconProvider()
    private let cache = NSCache<NSString, NSImage>()

    func icon(for item: FolderItem) -> NSImage {
        if item.kind == .web {
            return LinkIconStore.shared.icon(for: item)
                ?? NSImage(systemSymbolName: "globe", accessibilityDescription: item.name) ?? NSImage()
        }
        let key = item.location as NSString
        if let cached = cache.object(forKey: key) { return cached }
        // Resolve symlinks (e.g. /Applications/Safari.app) so the icon has no alias arrow.
        let path = URL(fileURLWithPath: item.location).resolvingSymlinksInPath().path
        let image = NSWorkspace.shared.icon(forFile: path)
        // Workspace icons are nominally 32 pt; SwiftUI rasterizes at that size and upscales,
        // which blurs the 1024 px Dock icon. A large nominal size selects the high-res reps.
        image.size = NSSize(width: 512, height: 512)
        cache.setObject(image, forKey: key)
        return image
    }
}
