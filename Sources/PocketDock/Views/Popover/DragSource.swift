import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// AppKit overlay for a popover cell. SwiftUI's `onDrag` doesn't report where a drag ended,
/// which drag-out-to-remove needs, so clicks, hover, drags and the context menu are handled here.
struct DragSource: NSViewRepresentable {
    let item: FolderItem
    /// Stack items drag out as real files (into Mail, Slack, Finder…) instead of being removed.
    var exportsFile = false
    var onClick: () -> Void
    var onHover: (Bool) -> Void
    var onDragStart: () -> Void
    var onDragEnd: (_ outsidePopover: Bool) -> Void
    var menu: () -> NSMenu

    func makeNSView(context: Context) -> DragSourceView {
        let view = DragSourceView()
        view.setAccessibilityElement(false)
        updateNSView(view, context: context)
        return view
    }

    func updateNSView(_ view: DragSourceView, context: Context) {
        view.item = item
        view.exportsFile = exportsFile
        view.onClick = onClick
        view.onHover = onHover
        view.onDragStart = onDragStart
        view.onDragEnd = onDragEnd
        view.menuProvider = menu
        view.toolTip = item.kind == .web ? item.location : item.name
    }
}

final class DragSourceView: NSView, NSDraggingSource {
    var item: FolderItem?
    var exportsFile = false
    var onClick: () -> Void = {}
    var onHover: (Bool) -> Void = { _ in }
    var onDragStart: () -> Void = {}
    var onDragEnd: (Bool) -> Void = { _ in }
    var menuProvider: () -> NSMenu = { NSMenu() }

    private var mouseDownEvent: NSEvent?
    private var isDragging = false
    private var tracking: NSTrackingArea?

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self)
        addTrackingArea(area)
        tracking = area
    }

    override func mouseEntered(with event: NSEvent) { onHover(true) }
    override func mouseExited(with event: NSEvent) { onHover(false) }

    override func mouseDown(with event: NSEvent) {
        mouseDownEvent = event
        isDragging = false
    }

    override func mouseDragged(with event: NSEvent) {
        guard let down = mouseDownEvent, !isDragging, let item else { return }
        let start = down.locationInWindow, now = event.locationInWindow
        guard hypot(now.x - start.x, now.y - start.y) > 4 else { return }
        isDragging = true
        onHover(false)

        let writer: NSPasteboardWriting
        if exportsFile, let url = item.url {
            writer = url as NSURL
        } else {
            let pasteboardItem = NSPasteboardItem()
            pasteboardItem.setString(item.id.uuidString, forType: NSPasteboard.PasteboardType(UTType.pocketDockItem.identifier))
            writer = pasteboardItem
        }
        let draggingItem = NSDraggingItem(pasteboardWriter: writer)
        let iconSide: CGFloat = 58
        let iconFrame = NSRect(x: bounds.midX - iconSide / 2,
                               y: isFlipped ? 6 : bounds.maxY - 6 - iconSide,
                               width: iconSide, height: iconSide)
        draggingItem.setDraggingFrame(iconFrame, contents: MainActor.assumeIsolated { IconProvider.shared.icon(for: item) })

        onDragStart()
        let session = beginDraggingSession(with: [draggingItem], event: down, source: self)
        session.animatesToStartingPositionsOnCancelOrFail = false
    }

    override func mouseUp(with event: NSEvent) {
        if mouseDownEvent != nil, !isDragging, bounds.contains(convert(event.locationInWindow, from: nil)) {
            onClick()
        }
        mouseDownEvent = nil
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        menuProvider()
    }

    // MARK: NSDraggingSource

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        if exportsFile { return context == .withinApplication ? [] : [.copy, .move, .link, .generic] }
        return context == .withinApplication ? .move : []
    }

    func draggingSession(_ session: NSDraggingSession, movedTo screenPoint: NSPoint) {
        guard !exportsFile else { return }
        let outside = !(window?.frame.contains(screenPoint) ?? true)
        (outside ? NSCursor.disappearingItem : NSCursor.arrow).set()
    }

    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        let outside = !(window?.frame.contains(screenPoint) ?? true)
        NSCursor.arrow.set()
        isDragging = false
        mouseDownEvent = nil
        onDragEnd(outside)
    }
}
