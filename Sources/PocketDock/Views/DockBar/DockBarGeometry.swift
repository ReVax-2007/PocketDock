import CoreGraphics
import Foundation

/// Positions along the dock's axis, shared by drawing and hit-testing so what you see is what you click.
/// "Along" runs left→right (bottom dock) or top→bottom (side docks); "across" runs inward from the screen edge.
struct DockBarGeometry {
    let elements: [DockElement]
    let base: CGFloat
    let large: CGFloat

    let restCenters: [CGFloat]
    let lengths: [CGFloat]
    let restLength: CGFloat

    var padding: CGFloat { max(4, base * 0.09) }
    let dotSpace: CGFloat = 7
    let edgeGap: CGFloat = 4
    let separatorLength: CGFloat = 17
    var tileLength: CGFloat { base + max(4, base * 0.12) }
    /// Thickness of the glass bar at rest.
    var thickness: CGFloat { base + padding * 2 + dotSpace }
    /// How far magnification can push the bar past its rest length on each side.
    var maxSpread: CGFloat { (large - base) * 3 }

    /// The geometry for these settings, with icons shrunk (as the macOS Dock does) when the
    /// dock would otherwise be longer than `available` points.
    static func fitted(elements: [DockElement], prefs: DockBarPreferences, available: CGFloat) -> DockBarGeometry {
        let tiles = CGFloat(elements.filter { $0.tile != nil }.count)
        let separators = CGFloat(elements.count) - tiles
        // restLength ≈ tiles·1.12·base + separators·17 + 2·0.09·base for icons above ~34 pt.
        let fit = (available - separators * 17) / (tiles * 1.12 + 0.18)
        let base = max(16, min(CGFloat(prefs.iconSize), fit.rounded(.down)))
        let large = prefs.magnify ? max(base, CGFloat(prefs.magnifiedSize)) : base
        return DockBarGeometry(elements: elements, base: base, large: large)
    }

    init(elements: [DockElement], base: CGFloat, large: CGFloat) {
        self.elements = elements
        self.base = base
        self.large = max(base, large)
        let padding = max(4, base * 0.09)
        let tileLength = base + max(4, base * 0.12)
        var position = padding
        var centers: [CGFloat] = []
        var lengths: [CGFloat] = []
        for element in elements {
            let length = element.tile == nil ? 17 : tileLength
            centers.append(position + length / 2)
            lengths.append(length)
            position += length
        }
        restCenters = centers
        self.lengths = lengths
        restLength = position + padding
    }

    struct Layout {
        var centers: [CGFloat]
        var sizes: [CGFloat]
        /// Bar extent along the axis; magnification grows it past 0…restLength.
        var start: CGFloat
        var end: CGFloat
    }

    /// Icon sizes and centres with the pointer at `hover` (an along-axis position), Dock-style:
    /// icons near the pointer grow and push their neighbours outward, keeping the pointer's icon under it.
    func layout(hover: CGFloat?) -> Layout {
        let restSizes = elements.map { $0.tile == nil ? 0 : base }
        guard let hover, large > base else {
            return Layout(centers: restCenters, sizes: restSizes, start: 0, end: restLength)
        }
        let range = tileLength * 2.6
        var extras = [CGFloat](repeating: 0, count: elements.count)
        for index in elements.indices where elements[index].tile != nil {
            let distance = abs(restCenters[index] - hover)
            guard distance < range else { continue }
            extras[index] = (large - base) * cos(distance / range * .pi / 2)
        }
        // Growth that happens before the pointer is pushed outward-left so the pointer's icon stays put.
        var before: CGFloat = 0
        for index in elements.indices {
            let low = restCenters[index] - lengths[index] / 2
            let high = restCenters[index] + lengths[index] / 2
            if high <= hover {
                before += extras[index]
            } else if low < hover {
                before += extras[index] * (hover - low) / lengths[index]
            }
        }
        var accumulated: CGFloat = 0
        var centers: [CGFloat] = []
        for index in elements.indices {
            centers.append(restCenters[index] + accumulated + extras[index] / 2 - before)
            accumulated += extras[index]
        }
        let sizes = zip(restSizes, extras).map { $0 == 0 ? 0 : $0 + $1 }
        return Layout(centers: centers, sizes: sizes, start: -before, end: restLength + accumulated - before)
    }

    /// The tile drawn at `point` along the axis, if any.
    func tileIndex(at point: CGFloat, in layout: Layout) -> Int? {
        elements.indices.first { index in
            guard elements[index].tile != nil else { return false }
            let half = (tileLength + layout.sizes[index] - base) / 2
            return abs(point - layout.centers[index]) <= half
        }
    }
}

extension DockBarGeometry {
    /// The elements with tile `id` moved to the slot nearest `along`, staying within its own section
    /// and never passing a fixed tile (Finder, Trash). Unchanged if the tile can't move.
    func reordered(moving id: String, to along: CGFloat) -> [DockElement] {
        guard let dragged = elements.first(where: { $0.id == id })?.tile, dragged.canMove else { return elements }
        let slots = elements.indices.filter { elements[$0].tile.map { $0.section == dragged.section && $0.canMove } ?? false }
        guard let nearest = slots.min(by: { abs(restCenters[$0] - along) < abs(restCenters[$1] - along) }),
              let target = slots.firstIndex(of: nearest)
        else { return elements }
        var order = slots.map { elements[$0] }
        order.removeAll { $0.id == id }
        order.insert(.tile(dragged), at: min(target, order.count))
        var result = elements
        for (slot, element) in zip(slots, order) { result[slot] = element }
        return result
    }
}

extension DockBarGeometry {
    /// The elements with `tiles` inserted into their section at the slot nearest `along` (where a
    /// drop would put them). A tile already in the dock moves rather than appearing twice. Finder
    /// stays first and the Trash last.
    func inserting(_ tiles: [DockTile], at along: CGFloat) -> [DockElement] {
        guard let section = tiles.first?.section else { return elements }
        let ids = Set(tiles.map(\.id))
        let slots = elements.indices.filter { index in
            guard let tile = elements[index].tile else { return false }
            return tile.section == section && tile.canMove && !ids.contains(tile.id)
        }
        let insertAt: Int
        if let next = slots.first(where: { restCenters[$0] > along }) {
            insertAt = next
        } else if let last = slots.last {
            insertAt = last + 1
        } else if section == .main {
            insertAt = (elements.firstIndex { $0.tile?.kind == .finder } ?? -1) + 1
        } else {
            insertAt = elements.firstIndex { $0.tile?.kind == .trash } ?? elements.count
        }
        var result: [DockElement] = []
        for (index, element) in elements.enumerated() {
            if index == insertAt { result += tiles.map(DockElement.tile) }
            if !ids.contains(element.id) { result.append(element) }
        }
        if insertAt >= elements.count { result += tiles.map(DockElement.tile) }
        return result
    }
}
