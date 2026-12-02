import AppKit
import Quartz

/// Borderless glass panel that takes key focus without activating PocketDock,
/// so the app you were using stays frontmost.
final class PopoverPanel: NSPanel {
    var keyHandler: ((NSEvent) -> Bool)?
    var previewSource: QuickLookSource?

    init(contentRect: NSRect) {
        super.init(contentRect: contentRect, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isFloatingPanel = true
        // Above PocketDock's own dock (Dock level) so the dock never covers a popover.
        level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.dockWindow)) + 1)
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        backgroundColor = .clear
        isOpaque = false
        hasShadow = true
        hidesOnDeactivate = false
        isMovable = false
        isReleasedWhenClosed = false
        animationBehavior = .none
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, keyHandler?(event) == true { return }
        super.sendEvent(event)
    }

    // MARK: Quick Look

    override func acceptsPreviewPanelControl(_ panel: QLPreviewPanel!) -> Bool {
        previewSource != nil
    }

    override func beginPreviewPanelControl(_ panel: QLPreviewPanel!) {
        panel.dataSource = previewSource
    }

    override func endPreviewPanelControl(_ panel: QLPreviewPanel!) {
        panel.dataSource = nil
    }
}

final class QuickLookSource: NSObject, QLPreviewPanelDataSource {
    var url: URL?

    func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int {
        url == nil ? 0 : 1
    }

    func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> QLPreviewItem! {
        url as NSURL?
    }
}

/// Where the popover attaches: the clicked Dock icon, the menu bar item, or (for the launcher)
/// the middle of the screen the pointer is on.
struct PopoverAnchor {
    enum Edge { case bottom, left, right, top, center }

    var point: NSPoint
    var edge: Edge
    /// Distance from `point` to where the popover may start; clears a Dock icon by default.
    var clearance: CGFloat = 40

    /// A Dock click lands here a moment later, so the pointer is still over the icon.
    static func dockClick() -> PopoverAnchor {
        PopoverAnchor(point: NSEvent.mouseLocation, edge: dockEdge())
    }

    /// The screen edge the user put the Dock on (System Settings › Desktop & Dock).
    static func dockEdge() -> Edge {
        let orientation = UserDefaults(suiteName: "com.apple.dock")?.string(forKey: "orientation") ?? "bottom"
        return orientation == "left" ? .left : orientation == "right" ? .right : .bottom
    }

    func frame(for size: CGSize) -> NSRect {
        let screen = NSScreen.screens.first { NSMouseInRect(point, $0.frame, false) } ?? NSScreen.main ?? NSScreen.screens[0]
        let visible = screen.visibleFrame
        let gap: CGFloat = 10
        // With an auto-hiding Dock, visibleFrame reaches the screen edge; clear the icon instead.
        let iconClearance = clearance
        var origin: NSPoint
        switch edge {
        case .bottom:
            origin = NSPoint(x: point.x - size.width / 2, y: max(visible.minY, point.y + iconClearance) + gap)
        case .left:
            origin = NSPoint(x: max(visible.minX, point.x + iconClearance) + gap, y: point.y - size.height / 2)
        case .right:
            origin = NSPoint(x: min(visible.maxX, point.x - iconClearance) - size.width - gap, y: point.y - size.height / 2)
        case .top:
            origin = NSPoint(x: point.x - size.width / 2, y: point.y - size.height - gap)
        case .center:
            // Spotlight's spot: centred, with its top a quarter of the way down.
            origin = NSPoint(x: visible.midX - size.width / 2, y: visible.maxY - visible.height * 0.25 - size.height)
        }
        origin.x = min(max(origin.x, visible.minX + gap), visible.maxX - size.width - gap)
        origin.y = min(max(origin.y, visible.minY + gap), visible.maxY - size.height - gap)
        return NSRect(origin: origin, size: size)
    }

    /// The point the open animation grows from, in the panel's own coordinates.
    func growthOrigin(in frame: NSRect) -> CGPoint {
        let x = min(max(point.x - frame.minX, 0), frame.width)
        let y = min(max(point.y - frame.minY, 0), frame.height)
        switch edge {
        case .bottom: return CGPoint(x: x, y: 0)
        case .top: return CGPoint(x: x, y: frame.height)
        case .left: return CGPoint(x: 0, y: y)
        case .right: return CGPoint(x: frame.width, y: y)
        case .center: return CGPoint(x: frame.width / 2, y: frame.height / 2)
        }
    }
}

enum PopoverLayout {
    /// Tall enough for icon, name, and a git branch line under project folders.
    static let cell = CGSize(width: 84, height: 96)
    static let columnSpacing: CGFloat = 6
    static let rowSpacing: CGFloat = 8
    static let padding: CGFloat = 16
    static let header: CGFloat = 40
    static let footer: CGFloat = 22
    static let cornerRadius: CGFloat = 20

    static func gridHeight(rows: Int) -> CGFloat {
        CGFloat(rows) * cell.height + CGFloat(rows - 1) * rowSpacing
    }

    /// At least wide enough for the title, filter field and edit button.
    static func size(columns: Int, rows: Int) -> CGSize {
        let width = CGFloat(columns) * cell.width + CGFloat(columns - 1) * columnSpacing + padding * 2
        let height = padding + header + 8 + gridHeight(rows: rows) + footer + padding / 2
        return CGSize(width: max(width, 300), height: height)
    }
}
