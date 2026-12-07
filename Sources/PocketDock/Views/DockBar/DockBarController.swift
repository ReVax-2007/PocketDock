import AppKit
import Observation
import SwiftUI
import UniformTypeIdentifiers

/// PocketDock's own dock: a panel on the chosen screen edge with magnification, auto-hide,
/// context menus and file drops. Shown while PocketDock replaces the macOS Dock.
@MainActor
final class DockBarController {
    private let model: DockBarModel
    private let state = DockBarState()
    /// While a folder popover is open the dock stays revealed and unmagnified.
    var isPopoverOpen: () -> Bool = { false }

    private var panel: NSPanel?
    private var eventView: DockEventView?
    /// Pointer-move monitors (here and in other apps). Nothing runs while the pointer is still.
    private var pointerMonitors: [Any] = []
    /// One-shot wake-up for auto-hide's delay after the pointer leaves.
    private var hideTimer: Timer?
    private var screenObserver: NSObjectProtocol?
    private var revealed = true
    private var leftAt: Date?
    fileprivate var menuOpen = false
    fileprivate var dragging = false
    /// The tiles as they were when a rearranging drag began.
    private var dragOrigin: [DockElement]?

    init(model: DockBarModel) {
        self.model = model
    }

    private var prefs: DockBarPreferences { model.settings.prefs }
    private var vertical: Bool { prefs.position != .bottom }

    private var geometry: DockBarGeometry {
        DockBarGeometry.fitted(elements: model.elements, prefs: prefs, available: state.available)
    }

    // MARK: Lifecycle

    func show() {
        guard panel == nil else { return }
        let panel = DockPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.keyHandler = { [weak self] event in self?.handleKey(event) ?? false }
        panel.onResignKey = { [weak self] in self?.endKeyboardFocus() }
        state.showMenu = { [weak self] id in self?.showMenu(forTileID: id) }
        state.activateTile = { [weak self] id in self?.activate(tileID: id) }
        panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.dockWindow)))
        // Like the system Dock: on every Space, but not over full-screen apps.
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.isMovable = false
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .none
        panel.acceptsMouseMovedEvents = true

        let container = NSView()
        let host = NSHostingView(rootView: DockBarView(model: model, state: state))
        host.autoresizingMask = [.width, .height]
        container.addSubview(host)
        let events = DockEventView(controller: self)
        events.autoresizingMask = [.width, .height]
        container.addSubview(events)
        panel.contentView = container

        self.panel = panel
        eventView = events
        revealed = true
        layout()
        panel.orderFrontRegardless()

        // Mouse events, unlike key events, can be monitored in other apps without Accessibility access.
        let pointer: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged]
        if let global = NSEvent.addGlobalMonitorForEvents(matching: pointer, handler: { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }) {
            pointerMonitors.append(global)
        }
        if let local = NSEvent.addLocalMonitorForEvents(matching: pointer, handler: { [weak self] event in
            MainActor.assumeIsolated { self?.tick() }
            return event
        }) {
            pointerMonitors.append(local)
        }
        screenObserver = NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                                                object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.layout() }
        }
        observeContent()
    }

    func hide() {
        pointerMonitors.forEach(NSEvent.removeMonitor)
        pointerMonitors.removeAll()
        hideTimer?.invalidate()
        hideTimer = nil
        panel?.orderOut(nil)
        panel = nil
        eventView = nil
        state.hover = nil
        if let screenObserver { NotificationCenter.default.removeObserver(screenObserver) }
        screenObserver = nil
    }

    /// Re-lays out after a settings change (size, position, magnification, auto-hide).
    func settingsChanged() {
        guard panel != nil else { return }
        if !prefs.autoHide { setRevealed(true, animated: true) }
        layout()
    }

    /// Resizes the panel whenever the tiles change (apps launch or quit, folders are added).
    private func observeContent() {
        withObservationTracking {
            _ = model.elements
            _ = model.settings.prefs
        } onChange: { [weak self] in
            Task { @MainActor in
                guard let self, self.panel != nil else { return }
                self.layout()
                self.observeContent()
            }
        }
    }

    // MARK: Layout

    /// The display the dock is on when it follows the pointer; falls back to the main display if
    /// that display is gone or the dock is set to stay on the main one.
    private var dockDisplayID: CGDirectDisplayID?

    private var screen: NSScreen? {
        let screens = NSScreen.screens
        if prefs.display == .followPointer, let id = dockDisplayID,
           let match = screens.first(where: { $0.displayID == id }) {
            return match
        }
        return screens.first
    }

    /// Pushing the pointer against the dock edge of another display moves the dock there.
    private func followPointer(_ mouse: NSPoint) {
        guard prefs.display == .followPointer, NSScreen.screens.count > 1, !dragging, !isPopoverOpen(),
              let index = Self.displayIndex(withDockEdgeAt: mouse, frames: NSScreen.screens.map(\.frame), position: prefs.position),
              let target = NSScreen.screens[index].displayID, target != screen?.displayID
        else { return }
        dockDisplayID = target
        state.hover = nil
        layout()
    }

    /// Index of the display whose `position` edge the point is pressed against, if any. Only outer
    /// edges count: crossing the border into a neighbouring display doesn't move the dock.
    nonisolated static func displayIndex(withDockEdgeAt point: NSPoint, frames: [NSRect], position: DockBarPreferences.Position) -> Int? {
        frames.firstIndex { frame in
            guard atEdge(point, of: frame, position: position) else { return false }
            let beyond: NSPoint
            switch position {
            case .bottom: beyond = NSPoint(x: point.x, y: frame.minY - 4)
            case .right: beyond = NSPoint(x: frame.maxX + 4, y: point.y)
            case .left: beyond = NSPoint(x: frame.minX - 4, y: point.y)
            }
            return !frames.contains { $0.contains(beyond) }
        }
    }

    nonisolated static func atEdge(_ point: NSPoint, of area: NSRect, position: DockBarPreferences.Position) -> Bool {
        guard area.insetBy(dx: -1, dy: -1).contains(point) else { return false }
        switch position {
        case .bottom: return point.y <= area.minY + 2
        case .right: return point.x >= area.maxX - 2
        case .left: return point.x <= area.minX + 2
        }
    }

    private func panelSize(for geometry: DockBarGeometry) -> CGSize {
        let labelRoom: CGFloat = vertical ? 280 : 44
        state.labelRoom = labelRoom
        // One spare tile of room, for the gap a drop preview opens.
        let along = geometry.restLength + geometry.maxSpread * 2 + 40 + geometry.tileLength
        let across = geometry.edgeGap + geometry.thickness + (geometry.large - geometry.base) + labelRoom
        return vertical ? CGSize(width: across, height: along) : CGSize(width: along, height: across)
    }

    private func frame(revealed: Bool) -> NSRect {
        guard let screen else { return .zero }
        let size = state.panelSize
        let area = screen.frame
        // Hidden: slid outward by the bar's thickness, and faded.
        let shift = revealed ? 0 : geometry.edgeGap + geometry.thickness + 4
        switch prefs.position {
        case .bottom:
            return NSRect(x: area.midX - size.width / 2, y: area.minY - shift, width: size.width, height: size.height)
        case .right:
            let y = screen.visibleFrame.midY - size.height / 2
            return NSRect(x: area.maxX - size.width + shift, y: y, width: size.width, height: size.height)
        case .left:
            let y = screen.visibleFrame.midY - size.height / 2
            return NSRect(x: area.minX - shift, y: y, width: size.width, height: size.height)
        }
    }

    private func layout() {
        guard let panel, let screen else { return }
        let visible = screen.visibleFrame
        state.available = (vertical ? visible.height : screen.frame.width) - 16
        state.panelSize = panelSize(for: geometry)
        if prefs.autoHide == false { revealed = true }
        panel.setFrame(frame(revealed: revealed), display: true)
        panel.alphaValue = revealed ? 1 : 0
        panel.ignoresMouseEvents = true // tick() lets events in only over the bar itself
    }

    private func setRevealed(_ reveal: Bool, animated: Bool) {
        guard let panel, reveal != revealed else { return }
        revealed = reveal
        if !reveal { panel.ignoresMouseEvents = true }
        if !reveal { state.hover = nil }
        let target = frame(revealed: reveal)
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        NSAnimationContext.runAnimationGroup { context in
            context.duration = animated && !reduceMotion ? 0.22 : 0
            context.timingFunction = CAMediaTimingFunction(name: reveal ? .easeOut : .easeIn)
            panel.animator().setFrame(reduceMotion ? frame(revealed: true) : target, display: true)
            panel.animator().alphaValue = reveal ? 1 : 0
        }
    }

    // MARK: Pointer

    /// Along-axis bar coordinate for a point in the panel's (flipped) coordinates.
    fileprivate func along(_ point: NSPoint) -> CGFloat {
        let raw = vertical ? point.y : point.x
        let axis = vertical ? state.panelSize.height : state.panelSize.width
        return raw - (axis - geometry.restLength) / 2
    }

    fileprivate func pointerMoved(to point: NSPoint) {
        guard !isPopoverOpen() else { state.hover = nil; return }
        let value = along(point)
        let geometry = geometry
        state.hover = (value >= -geometry.maxSpread && value <= geometry.restLength + geometry.maxSpread) ? value : nil
    }

    fileprivate func pointerLeft() {
        state.hover = nil
    }

    /// Distance from the screen edge for a point in the panel's (flipped) coordinates.
    private func across(_ point: NSPoint) -> CGFloat {
        switch prefs.position {
        case .bottom: state.panelSize.height - point.y
        case .right: state.panelSize.width - point.x
        case .left: point.x
        }
    }

    /// The tile drawn under `point`, checked along the bar and out from the screen edge, so the
    /// transparent label strip beside the bar (where popovers sit) never counts as a tile.
    private func tileIndex(at point: NSPoint, geometry: DockBarGeometry, layout: DockBarGeometry.Layout) -> Int? {
        guard let index = geometry.tileIndex(at: along(point), in: layout) else { return nil }
        let depth = geometry.edgeGap + geometry.thickness + layout.sizes[index] - geometry.base + 2
        return across(point) <= depth ? index : nil
    }

    fileprivate func tile(at point: NSPoint) -> DockTile? {
        let geometry = geometry
        let layout = geometry.layout(hover: state.hover)
        return tileIndex(at: point, geometry: geometry, layout: layout).flatMap { geometry.elements[$0].tile }
    }

    fileprivate func click(at point: NSPoint) {
        let geometry = geometry
        let layout = geometry.layout(hover: state.hover)
        guard let index = tileIndex(at: point, geometry: geometry, layout: layout) else { return }
        activate(index: index, in: geometry)
    }

    private func activate(index: Int, in geometry: DockBarGeometry) {
        guard let tile = geometry.elements[index].tile else { return }
        state.hover = nil
        model.activate(tile, anchor: anchor(forTileAt: index, in: geometry))
        switch tile.kind {
        case .folder, .stack: state.openTileID = isPopoverOpen() ? tile.id : nil
        default: break
        }
    }

    private func activate(tileID: String) {
        let geometry = geometry
        guard let index = geometry.elements.firstIndex(where: { $0.id == tileID }) else { return }
        endKeyboardFocus()
        activate(index: index, in: geometry)
    }

    // MARK: Keyboard

    /// ⌃⌥D: the dock takes keyboard focus (sliding in if hidden) with the first tile selected.
    func focusWithKeyboard() {
        guard let panel = panel as? DockPanel else { NSSound.beep(); return }
        leftAt = nil
        setRevealed(true, animated: true)
        panel.acceptsKeyFocus = true
        panel.ignoresMouseEvents = false
        panel.makeKeyAndOrderFront(nil)
        state.hover = nil
        focus(DockKeyboard.move(from: nil, by: 1, in: model.elements))
    }

    func endKeyboardFocus() {
        guard state.focusedIndex != nil || (panel as? DockPanel)?.acceptsKeyFocus == true else { return }
        state.focusedIndex = nil
        if let panel = panel as? DockPanel {
            panel.acceptsKeyFocus = false
            if panel.isKeyWindow { panel.resignKey() }
        }
        tick()
    }

    private func focus(_ index: Int?) {
        guard let index, let tile = model.elements[index].tile else { return }
        state.focusedIndex = index
        // VoiceOver users hear where focus went without needing to find the panel.
        NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested,
                             userInfo: [.announcement: tile.title + (tile.running ? ", running" : ""),
                                        .priority: NSAccessibilityPriorityLevel.high.rawValue])
    }

    /// Arrows or Tab move, a letter jumps, Return/Space opens, ⇧F10 or ⌃Return shows the menu, Esc leaves.
    private func handleKey(_ event: NSEvent) -> Bool {
        guard let index = state.focusedIndex else { return false }
        let elements = model.elements
        guard elements.indices.contains(index) else { endKeyboardFocus(); return true }
        let flags = event.modifierFlags
        let isReturn = event.keyCode == 36 || event.keyCode == 76
        if isReturn && flags.contains(.control) {                                        // ⌃Return
            showMenu(forTileAt: index)
            return true
        }
        switch event.keyCode {
        case 123, 126: focus(DockKeyboard.move(from: index, by: -1, in: elements))      // ← ↑
        case 124, 125: focus(DockKeyboard.move(from: index, by: 1, in: elements))       // → ↓
        case 48: focus(DockKeyboard.move(from: index, by: flags.contains(.shift) ? -1 : 1, in: elements)) // Tab
        case 53: endKeyboardFocus()                                                      // Esc
        case 109 where flags.contains(.shift): showMenu(forTileAt: index)                // ⇧F10
        case 36, 76, 49: activate(tileID: elements[index].id)                            // Return, Space
        default:
            guard flags.isDisjoint(with: [.command, .control, .option]),
                  let letter = event.charactersIgnoringModifiers?.first, letter.isLetter || letter.isNumber
            else { return false }
            if let next = DockKeyboard.jump(to: letter, after: index, in: elements) { focus(next) } else { NSSound.beep() }
        }
        return true
    }

    private func showMenu(forTileID id: String) {
        guard let index = model.elements.firstIndex(where: { $0.id == id }) else { return }
        showMenu(forTileAt: index)
    }

    /// The tile's right-click menu, opened beside the tile (for the keyboard and VoiceOver).
    private func showMenu(forTileAt index: Int) {
        guard let panel, let view = eventView else { return }
        let geometry = geometry
        let screenPoint = anchor(forTileAt: index, in: geometry).point
        let windowPoint = panel.convertPoint(fromScreen: screenPoint)
        let menu = model.menu(for: geometry.elements[index].tile)
        menuOpen = true
        menu.popUp(positioning: nil, at: view.convert(windowPoint, from: nil), in: view)
        menuOpen = false
        tick()
    }

    /// Centre of a tile at rest, in screen coordinates, so its popover lines up with the icon and grows out of it.
    private func anchor(forTileAt index: Int, in geometry: DockBarGeometry) -> PopoverAnchor {
        guard let panel else { return PopoverAnchor(point: NSEvent.mouseLocation, edge: prefs.position.edge) }
        let axis = vertical ? state.panelSize.height : state.panelSize.width
        let along = (axis - geometry.restLength) / 2 + geometry.restCenters[index]
        let across = geometry.edgeGap + geometry.padding + geometry.dotSpace + geometry.base / 2
        let frame = panel.frame
        let point: NSPoint
        switch prefs.position {
        case .bottom: point = NSPoint(x: frame.minX + along, y: frame.minY + across)
        case .right: point = NSPoint(x: frame.maxX - across, y: frame.maxY - along)
        case .left: point = NSPoint(x: frame.minX + across, y: frame.maxY - along)
        }
        // Clear from the icon's centre to just past the bar's inner edge.
        return PopoverAnchor(point: point, edge: prefs.position.edge, clearance: geometry.base / 2 + geometry.padding + 2)
    }

    // MARK: Rearranging

    /// Starts dragging the tile under `point` along the dock. Returns false if it can't move.
    fileprivate func beginTileDrag(at point: NSPoint) -> Bool {
        let geometry = geometry
        let layout = geometry.layout(hover: state.hover)
        guard let index = tileIndex(at: point, geometry: geometry, layout: layout),
              let tile = geometry.elements[index].tile, tile.canMove
        else { return false }
        dragging = true
        state.hover = nil
        dragOrigin = geometry.elements
        state.previewOrder = geometry.elements
        state.dragID = tile.id
        continueTileDrag(to: point)
        return true
    }

    fileprivate func continueTileDrag(to point: NSPoint) {
        guard let id = state.dragID, let origin = dragOrigin,
              let tile = origin.first(where: { $0.id == id })?.tile else { return }
        let geometry = DockBarGeometry.fitted(elements: origin, prefs: prefs, available: state.available)
        let position = along(point)
        state.dragAlong = position
        // Off the bar's face or past either end: letting go removes it, as in the macOS Dock.
        let off = across(point) > geometry.edgeGap + geometry.thickness + 30
            || position < -geometry.tileLength || position > geometry.restLength + geometry.tileLength
        state.dragWillRemove = tile.canRemove && off
        if !state.dragWillRemove {
            state.previewOrder = geometry.reordered(moving: id, to: position)
        }
        (state.dragWillRemove ? NSCursor.disappearingItem : NSCursor.closedHand).set()
    }

    fileprivate func endTileDrag(at point: NSPoint) {
        continueTileDrag(to: point)
        defer {
            state.dragID = nil
            state.previewOrder = nil
            state.dragWillRemove = false
            dragOrigin = nil
            dragging = false
            NSCursor.arrow.set()
            tick()
        }
        guard let id = state.dragID, let origin = dragOrigin,
              let tile = origin.first(where: { $0.id == id })?.tile else { return }
        if state.dragWillRemove {
            model.remove(tile)
        } else if let order = state.previewOrder, order.map(\.id) != origin.map(\.id) {
            model.commitOrder(order.compactMap(\.tile).filter { $0.section == tile.section })
        }
    }

    fileprivate func menu(at point: NSPoint) -> NSMenu {
        model.menu(for: tile(at: point))
    }

    /// While files are dragged over the dock. Apps and folders that would be pinned get a live
    /// gap at the drop spot; otherwise the tile under the pointer magnifies as usual.
    fileprivate func dropOperation(at point: NSPoint, urls: [URL], fromPopover: Bool) -> NSDragOperation {
        let action = model.dropAction(for: urls, on: tile(at: point))
        guard case .pin(let section) = action else {
            state.previewOrder = nil
            pointerMoved(to: point)
            return DockBarModel.operation(for: action)
        }
        state.hover = nil
        state.previewOrder = DockBarGeometry.fitted(elements: model.elements, prefs: prefs, available: state.available)
            .inserting(model.dropTiles(for: urls, section: section), at: along(point))
        // Dragged out of a popover, the item moves from its folder into the dock.
        return fromPopover ? .move : .copy
    }

    fileprivate func itemURL(_ id: UUID) -> URL? { model.itemURL(id: id) }

    fileprivate func dropEnded() {
        state.previewOrder = nil
        state.hover = nil
    }

    fileprivate func performDrop(_ urls: [URL], at point: NSPoint) -> Bool {
        defer { dropEnded() }
        let action = model.dropAction(for: urls, on: tile(at: point))
        guard case .pin(let section) = action else { return model.performDrop(urls, action: action) }
        let order = state.previewOrder ?? DockBarGeometry.fitted(elements: model.elements, prefs: prefs, available: state.available)
            .inserting(model.dropTiles(for: urls, section: section), at: along(point))
        model.pin(urls, section: section, order: order)
        return true
    }

    /// The area the bar currently draws in, in screen coordinates.
    private func barRect() -> NSRect? {
        guard let panel else { return nil }
        let geometry = geometry
        let layout = geometry.layout(hover: state.hover)
        let axis = vertical ? state.panelSize.height : state.panelSize.width
        let offset = (axis - geometry.restLength) / 2
        let start = offset + layout.start - 6
        let end = offset + layout.end + 6
        let depth = geometry.edgeGap + geometry.thickness + (layout.sizes.max() ?? geometry.base) - geometry.base + 6
        let frame = panel.frame
        switch prefs.position {
        case .bottom: return NSRect(x: frame.minX + start, y: frame.minY, width: end - start, height: depth)
        case .right: return NSRect(x: frame.maxX - depth, y: frame.maxY - end, width: depth, height: end - start)
        case .left: return NSRect(x: frame.minX, y: frame.maxY - end, width: depth, height: end - start)
        }
    }

    /// Re-checks hover, click-through and auto-hide. Runs when the pointer moves, and once after a
    /// popover, menu or drag ends, since those can end with the pointer still.
    func tick() {
        guard let screen, panel != nil else { return }
        if state.openTileID != nil, !isPopoverOpen() { state.openTileID = nil }
        let mouse = NSEvent.mouseLocation
        followPointer(mouse)
        // Cheap check first: this runs on every pointer move anywhere on screen, and the layout
        // maths in barRect() is only needed when the pointer is near the dock's window.
        let nearDock = panel?.frame.insetBy(dx: -8, dy: -8).contains(mouse) ?? false
        let inBar = nearDock && (barRect()?.contains(mouse) ?? false)
        // The panel is larger than the bar (room for labels and magnification). Outside the bar it
        // ignores the mouse so clicks reach popovers and windows underneath.
        panel?.ignoresMouseEvents = !(revealed && (inBar || dragging))
        if !inBar, state.hover != nil, !dragging { state.hover = nil }

        guard prefs.autoHide else { return }
        if revealed {
            let busy = inBar || isPopoverOpen() || menuOpen || dragging || state.focusedIndex != nil
            if busy {
                leftAt = nil
                hideTimer?.invalidate()
            } else if let leftAt {
                if Date().timeIntervalSince(leftAt) > 0.5 { setRevealed(false, animated: true) }
            } else {
                leftAt = Date()
                scheduleHideCheck()
            }
        } else if Self.atEdge(mouse, of: (self.screen ?? screen).frame, position: prefs.position) {
            leftAt = nil
            setRevealed(true, animated: true)
        }
    }
}

extension DockBarController {
    /// Wakes once after auto-hide's delay, in case the pointer stays still after leaving the dock.
    fileprivate func scheduleHideCheck() {
        hideTimer?.invalidate()
        hideTimer = Timer.scheduledTimer(withTimeInterval: 0.55, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
    }
}

extension NSScreen {
    var displayID: CGDirectDisplayID? {
        deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
    }
}

/// Receives pointer, click, right-click and drop events for the whole dock. Only pixels the dock
/// draws receive events; the rest of the panel is transparent and clicks pass through.
private final class DockEventView: NSView {
    private unowned let controller: DockBarController
    private var tracking: NSTrackingArea?
    private var pressed = false
    private var downPoint: NSPoint?
    private var draggingTile = false

    init(controller: DockBarController) {
        self.controller = controller
        super.init(frame: .zero)
        registerForDraggedTypes([.fileURL, NSPasteboard.PasteboardType(UTType.pocketDockItem.identifier)])
        setAccessibilityElement(false)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self)
        addTrackingArea(area)
        tracking = area
    }

    private func local(_ event: NSEvent) -> NSPoint { convert(event.locationInWindow, from: nil) }

    override func mouseMoved(with event: NSEvent) { controller.pointerMoved(to: local(event)) }
    override func mouseEntered(with event: NSEvent) { controller.pointerMoved(to: local(event)) }
    override func mouseExited(with event: NSEvent) { controller.pointerLeft() }
    override func mouseDown(with event: NSEvent) {
        pressed = true
        downPoint = local(event)
    }

    /// A press that moves more than a few points becomes a rearranging drag.
    override func mouseDragged(with event: NSEvent) {
        guard let downPoint else { return }
        let point = local(event)
        if !draggingTile {
            guard hypot(point.x - downPoint.x, point.y - downPoint.y) > 5 else { return }
            draggingTile = controller.beginTileDrag(at: downPoint)
            pressed = false
            guard draggingTile else { return }
        }
        controller.continueTileDrag(to: point)
    }

    override func mouseUp(with event: NSEvent) {
        defer {
            pressed = false
            draggingTile = false
            downPoint = nil
        }
        if draggingTile {
            controller.endTileDrag(at: local(event))
        } else if pressed {
            controller.click(at: local(event))
        }
    }

    override func rightMouseDown(with event: NSEvent) {
        let menu = controller.menu(at: local(event))
        controller.menuOpen = true
        NSMenu.popUpContextMenu(menu, with: event, for: self)
        controller.menuOpen = false
        controller.tick()
    }

    // MARK: Drops

    /// Files from Finder, or an item dragged out of a PocketDock popover.
    private func dragged(_ sender: NSDraggingInfo) -> (urls: [URL], fromPopover: Bool) {
        let pasteboard = sender.draggingPasteboard
        let files = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        if !files.isEmpty { return (files, false) }
        let itemType = NSPasteboard.PasteboardType(UTType.pocketDockItem.identifier)
        let ids = (pasteboard.pasteboardItems ?? []).compactMap { $0.string(forType: itemType).flatMap(UUID.init(uuidString:)) }
        return (ids.compactMap(controller.itemURL), !ids.isEmpty)
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        controller.dragging = true
        return draggingUpdated(sender)
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        let (urls, fromPopover) = dragged(sender)
        return controller.dropOperation(at: convert(sender.draggingLocation, from: nil), urls: urls, fromPopover: fromPopover)
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        controller.dragging = false
        controller.dropEnded()
        controller.tick()
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        controller.dragging = false
        defer { controller.tick() }
        return controller.performDrop(dragged(sender).urls, at: convert(sender.draggingLocation, from: nil))
    }
}

/// The dock's window. It never takes keyboard focus except in keyboard mode (⌃⌥D), and it
/// handles keys itself there, so the app you were using stays active.
final class DockPanel: NSPanel {
    var acceptsKeyFocus = false
    var keyHandler: ((NSEvent) -> Bool)?
    var onResignKey: (() -> Void)?

    override var canBecomeKey: Bool { acceptsKeyFocus }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, keyHandler?(event) == true { return }
        super.sendEvent(event)
    }

    override func resignKey() {
        super.resignKey()
        onResignKey?()
    }
}
