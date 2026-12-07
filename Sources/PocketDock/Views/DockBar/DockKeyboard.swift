import Foundation

/// Which tile keyboard focus moves to in PocketDock's dock. Indexes are into the dock's elements;
/// separators are skipped.
enum DockKeyboard {
    /// `step` tiles on from `index` (negative goes back), stopping at the ends. With no current
    /// tile, moving forward starts at the first tile and moving back at the last.
    static func move(from index: Int?, by step: Int, in elements: [DockElement]) -> Int? {
        let tiles = elements.indices.filter { elements[$0].tile != nil }
        guard !tiles.isEmpty else { return nil }
        guard let index, let position = tiles.firstIndex(of: index) else {
            return step >= 0 ? tiles.first : tiles.last
        }
        return tiles[min(max(position + step, 0), tiles.count - 1)]
    }

    /// The next tile after `index` whose name starts with `letter`, wrapping around, like
    /// typing in a Finder list.
    static func jump(to letter: Character, after index: Int?, in elements: [DockElement]) -> Int? {
        let tiles = elements.indices.filter { elements[$0].tile != nil }
        guard !tiles.isEmpty else { return nil }
        let start = index.flatMap { tiles.firstIndex(of: $0) }.map { $0 + 1 } ?? 0
        let ordered = tiles[start...] + tiles[..<start]
        let prefix = String(letter).lowercased()
        return ordered.first { elements[$0].tile?.title.lowercased().hasPrefix(prefix) == true }
    }
}
