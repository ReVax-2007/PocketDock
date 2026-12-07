import AppKit
import Observation
import SwiftUI

/// Pointer state shared by the AppKit event view and the SwiftUI drawing.
@MainActor @Observable
final class DockBarState {
    /// Pointer position along the axis, in bar coordinates; nil when the pointer is away.
    var hover: CGFloat?
    var panelSize: CGSize = .zero
    /// Longest the bar may be along its edge before icons shrink to fit.
    var available: CGFloat = .greatestFiniteMagnitude
    /// Across-axis room reserved beside the bar for name labels.
    var labelRoom: CGFloat = 44
    /// The folder or stack tile whose popover is open; drawn highlighted.
    var openTileID: String?
    /// The tile selected in keyboard mode (⌃⌥D); drawn with a focus ring and its name.
    var focusedIndex: Int?
    /// Set by the controller, for the VoiceOver actions on each tile.
    @ObservationIgnored var showMenu: ((String) -> Void)?
    @ObservationIgnored var activateTile: ((String) -> Void)?
    /// While rearranging: the dragged tile, where the pointer is along the bar, the order it would
    /// drop into, and whether letting go now would remove it.
    var dragID: String?
    var dragAlong: CGFloat = 0
    var previewOrder: [DockElement]?
    var dragWillRemove = false
}

/// Draws the whole dock with absolute positions inside the panel. Hit-testing lives in
/// `DockBarController`, which uses the same `DockBarGeometry`.
struct DockBarView: View {
    let model: DockBarModel
    let state: DockBarState

    private var position: DockBarPreferences.Position { model.settings.prefs.position }
    private var vertical: Bool { position != .bottom }

    var body: some View {
        let geometry = DockBarGeometry.fitted(elements: state.previewOrder ?? model.elements,
                                              prefs: model.settings.prefs, available: state.available)
        let layout = geometry.layout(hover: state.hover)
        let offset = (axisLength - geometry.restLength) / 2
        // The name shows for the hovered tile, or in keyboard mode for the focused one.
        let focused = state.focusedIndex.flatMap { geometry.elements.indices.contains($0) ? $0 : nil }
        let hovered = state.hover.flatMap { geometry.tileIndex(at: $0, in: layout) } ?? focused

        ZStack(alignment: .topLeading) {
            background(geometry: geometry, layout: layout, offset: offset)

            ForEach(Array(geometry.elements.enumerated()), id: \.element.id) { index, element in
                if let tile = element.tile, tile.id == state.dragID {
                    // The tile being rearranged rides the pointer, lifted off the bar; it fades when
                    // letting go would remove it.
                    tileView(tile, size: layout.sizes[index], geometry: geometry)
                        .scaleEffect(state.dragWillRemove ? 0.8 : 1.06)
                        .opacity(state.dragWillRemove ? 0.45 : 1)
                        .shadow(color: .black.opacity(0.25), radius: 6, y: 3)
                        .position(point(along: offset + state.dragAlong,
                                        across: geometry.edgeGap + geometry.padding + geometry.dotSpace + layout.sizes[index] / 2 + 10))
                        .animation(.easeOut(duration: 0.12), value: state.dragWillRemove)
                } else if let tile = element.tile {
                    RoundedRectangle(cornerRadius: layout.sizes[index] * 0.26, style: .continuous)
                        .fill(.primary.opacity(state.openTileID == tile.id ? 0.16 : 0))
                        .frame(width: layout.sizes[index] + 8, height: layout.sizes[index] + 8)
                        .position(point(along: offset + layout.centers[index],
                                        across: geometry.edgeGap + geometry.padding + geometry.dotSpace + layout.sizes[index] / 2))
                        .animation(.easeOut(duration: 0.15), value: state.openTileID)
                    if focused == index {
                        RoundedRectangle(cornerRadius: (layout.sizes[index] + 10) * 0.26, style: .continuous)
                            .strokeBorder(Color.accentColor, lineWidth: 2.5)
                            .frame(width: layout.sizes[index] + 10, height: layout.sizes[index] + 10)
                            .position(point(along: offset + layout.centers[index],
                                            across: geometry.edgeGap + geometry.padding + geometry.dotSpace + layout.sizes[index] / 2))
                    }
                    tileView(tile, size: layout.sizes[index], geometry: geometry)
                        .position(point(along: offset + layout.centers[index],
                                        across: geometry.edgeGap + geometry.padding + geometry.dotSpace + layout.sizes[index] / 2))
                    Circle()
                        .fill(.primary.opacity(tile.running ? 0.8 : 0))
                        .frame(width: 4, height: 4)
                        .position(point(along: offset + layout.centers[index],
                                        across: geometry.edgeGap + geometry.padding / 2 + 3))
                } else {
                    Rectangle()
                        .fill(.primary.opacity(0.2))
                        .frame(width: vertical ? geometry.base * 0.8 : 1, height: vertical ? 1 : geometry.base * 0.8)
                        .position(point(along: offset + layout.centers[index],
                                        across: geometry.edgeGap + geometry.padding + geometry.dotSpace + geometry.base / 2))
                }
            }

            if let hovered, let tile = geometry.elements[hovered].tile {
                label(tile.title)
                    .position(point(along: offset + layout.centers[hovered],
                                    across: geometry.edgeGap + geometry.padding + geometry.dotSpace + layout.sizes[hovered] + 10
                                        + (vertical ? 130 : 13)))
            }
        }
        .frame(width: state.panelSize.width, height: state.panelSize.height)
        .animation(.spring(response: 0.18, dampingFraction: 0.9), value: state.hover)
        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: geometry.elements.map(\.id))
    }

    private var axisLength: CGFloat { vertical ? state.panelSize.height : state.panelSize.width }

    /// Converts along/across distances to SwiftUI coordinates (top-left origin) for the dock's edge.
    private func point(along: CGFloat, across: CGFloat) -> CGPoint {
        switch position {
        case .bottom: CGPoint(x: along, y: state.panelSize.height - across)
        case .right: CGPoint(x: state.panelSize.width - across, y: along)
        case .left: CGPoint(x: across, y: along)
        }
    }

    private func background(geometry: DockBarGeometry, layout: DockBarGeometry.Layout, offset: CGFloat) -> some View {
        let along = layout.end - layout.start
        let across = geometry.thickness
        let shape = RoundedRectangle(cornerRadius: min(20, geometry.base * 0.36), style: .continuous)
        return GlassBackground(radius: min(20, geometry.base * 0.36))
            .overlay(shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.35), .white.opacity(0.06)],
                                                       startPoint: .top, endPoint: .bottom), lineWidth: 1))
            .frame(width: vertical ? across : along, height: vertical ? along : across)
            .position(point(along: offset + (layout.start + layout.end) / 2, across: geometry.edgeGap + across / 2))
    }

    @ViewBuilder
    private func tileView(_ tile: DockTile, size: CGFloat, geometry: DockBarGeometry) -> some View {
        Group {
            if case .folder(let id) = tile.kind, let folder = model.store.folder(id) {
                FolderIconView(folder: folder, size: size)
            } else if let preview = tile.preview {
                FolderIconView(folder: preview, size: size)
            } else {
                Image(nsImage: model.icon(for: tile))
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
            }
        }
        .frame(width: size, height: size)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tile.title + (tile.running ? ", running" : ""))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { state.activateTile?(tile.id) }
        .accessibilityAction(named: "Show Menu") { state.showMenu?(tile.id) }
    }

    /// The name bubble, on the screen-centre side of the hovered icon.
    private func label(_ title: String) -> some View {
        let alignment: Alignment = position == .right ? .trailing : position == .left ? .leading : .center
        return Text(title)
            .font(.system(size: 12, weight: .medium))
            .lineLimit(1)
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(.regularMaterial, in: Capsule())
            .overlay(Capsule().strokeBorder(.primary.opacity(0.08)))
            .fixedSize()
            .frame(width: vertical ? 260 : 320, height: 26, alignment: alignment)
            .allowsHitTesting(false)
    }
}

/// Behind-window blur with rounded corners, matching the folder popover.
struct GlassBackground: NSViewRepresentable {
    let radius: CGFloat

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .popover
        view.blendingMode = .behindWindow
        view.state = .active
        view.maskImage = PopoverController.roundedMask(radius: radius)
        return view
    }

    /// Only rebuilt when the radius changes (icon size), not on every magnification frame.
    func updateNSView(_ view: NSVisualEffectView, context: Context) {
        guard view.maskImage?.capInsets.top != radius else { return }
        view.maskImage = PopoverController.roundedMask(radius: radius)
    }
}
