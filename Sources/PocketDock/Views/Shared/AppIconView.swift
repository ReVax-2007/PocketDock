import SwiftUI

/// PocketDock's own icon: a frosted folder of four app tiles resting on a glowing Dock shelf.
/// Drawn on the macOS icon grid (824 pt squircle on a 1024 pt canvas).
struct AppIconView: View {
    let size: CGFloat

    private static let tiles: [(Color, Color)] = [
        (Color(red: 1.00, green: 0.62, blue: 0.30), Color(red: 0.95, green: 0.38, blue: 0.16)), // orange
        (Color(red: 0.22, green: 0.86, blue: 0.80), Color(red: 0.05, green: 0.62, blue: 0.62)), // teal
        (Color(red: 0.36, green: 0.66, blue: 1.00), Color(red: 0.14, green: 0.42, blue: 0.95)), // blue
        (Color(red: 1.00, green: 0.86, blue: 0.36), Color(red: 0.97, green: 0.68, blue: 0.12)), // yellow
    ]

    var body: some View {
        let side = size * 824 / 1024
        let shape = RoundedRectangle(cornerRadius: side * 0.2237, style: .continuous)

        ZStack {
            shape.fill(LinearGradient(colors: [Color(red: 0.13, green: 0.20, blue: 0.34),
                                               Color(red: 0.04, green: 0.07, blue: 0.13)],
                                      startPoint: .top, endPoint: .bottom))
            // Cyan glow rising from the shelf.
            RadialGradient(colors: [Color(red: 0.20, green: 0.85, blue: 0.95).opacity(0.45), .clear],
                           center: UnitPoint(x: 0.5, y: 0.82), startRadius: 0, endRadius: side * 0.55)
            shelf(side: side)
            folder(side: side)
                .offset(y: side * 0.025)
        }
        .frame(width: side, height: side)
        .clipShape(shape)
        .overlay(shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.35), .white.opacity(0.04)],
                                                   startPoint: .top, endPoint: .bottom),
                                    lineWidth: side * 0.006))
        .shadow(color: .black.opacity(0.35), radius: side * 0.025, y: side * 0.016)
        .frame(width: size, height: size)
    }

    private func shelf(side: CGFloat) -> some View {
        let bar = RoundedRectangle(cornerRadius: side * 0.045, style: .continuous)
        return bar
            .fill(LinearGradient(colors: [.white.opacity(0.30), .white.opacity(0.10)], startPoint: .top, endPoint: .bottom))
            .overlay(bar.strokeBorder(.white.opacity(0.45), lineWidth: side * 0.004))
            .frame(width: side * 0.74, height: side * 0.09)
            .shadow(color: Color(red: 0.20, green: 0.85, blue: 0.95).opacity(0.8), radius: side * 0.04)
            .offset(y: side * 0.31)
    }

    private func folder(side: CGFloat) -> some View {
        let tileSide = side * 0.5
        let card = RoundedRectangle(cornerRadius: tileSide * 0.26, style: .continuous)
        let gap = tileSide * 0.08
        let inset = tileSide * 0.14
        let app = (tileSide - inset * 2 - gap) / 2

        return card
            .fill(.white.opacity(0.16))
            .background(card.fill(Color(red: 0.55, green: 0.70, blue: 0.90).opacity(0.18)).blur(radius: side * 0.01))
            .overlay(card.strokeBorder(LinearGradient(colors: [.white.opacity(0.75), .white.opacity(0.12)],
                                                      startPoint: .top, endPoint: .bottom),
                                       lineWidth: side * 0.006))
            .overlay(
                VStack(spacing: gap) {
                    ForEach(0..<2, id: \.self) { row in
                        HStack(spacing: gap) {
                            ForEach(0..<2, id: \.self) { column in
                                let colors = Self.tiles[row * 2 + column]
                                RoundedRectangle(cornerRadius: app * 0.28, style: .continuous)
                                    .fill(LinearGradient(colors: [colors.0, colors.1], startPoint: .top, endPoint: .bottom))
                                    .overlay(RoundedRectangle(cornerRadius: app * 0.28, style: .continuous)
                                        .fill(LinearGradient(colors: [.white.opacity(0.35), .clear], startPoint: .top, endPoint: .center)))
                                    .frame(width: app, height: app)
                                    .shadow(color: .black.opacity(0.25), radius: side * 0.008, y: side * 0.006)
                            }
                        }
                    }
                }
            )
            .frame(width: tileSide, height: tileSide)
            .shadow(color: .black.opacity(0.35), radius: side * 0.03, y: side * 0.02)
    }
}
