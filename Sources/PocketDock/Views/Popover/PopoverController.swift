import AppKit
import Quartz
import SwiftUI

/// Shows one folder popover at a time, springs it open from its anchor,
/// and dismisses it on an outside click or Esc.
@MainActor
final class PopoverController {
    private let store: FolderStore
    private let openEditor: (UUID?) -> Void
    private var panel: PopoverPanel?
    private var model: PopoverViewModel?
    private var monitors: [Any] = []
    private var lastClose: (id: UUID, time: Date)?
    private let quickLook = QuickLookSource()
    /// Watches the open stack's directory; stopped when the popover closes.
    private var stackWatcher: FileWatcher?
    /// The folder whose contents are being read for a popover about to open.
    private var loadingStack: URL?

    /// Sort, grid and tint for a real directory opened as a stack.
    var stackPrefs: (URL) -> StackPreferences = { _ in StackPreferences() }
    var openStackSettings: (URL) -> Void = { _ in }
    /// After any popover closes (the dock re-checks auto-hide and its highlight).
    var onClose: () -> Void = {}

    init(store: FolderStore, openEditor: @escaping (UUID?) -> Void) {
        self.store = store
        self.openEditor = openEditor
    }

    func toggle(_ id: UUID, anchor: PopoverAnchor) {
        if model?.folderID == id {
            dismiss()
            return
        }
        // Clicking the Dock icon of an open folder closes it via the outside-click monitor;
        // the URL that same click sends a moment later must not reopen it.
        if let last = lastClose, last.id == id, Date().timeIntervalSince(last.time) < 0.6 {
            return
        }
        dismiss(animated: false)
        show(id, anchor: anchor)
    }

    /// Opens a directory pinned in the Dock (Downloads, OneDrive…) as a stack.
    func toggleStack(_ url: URL, anchor: PopoverAnchor) {
        let id = StackLoader.stableID(for: url)
        if model?.folderID == id {
            dismiss()
            return
        }
        if let last = lastClose, last.id == id, Date().timeIntervalSince(last.time) < 0.6 {
            return
        }
        // Contents load in the background; a second click while loading isn't queued again.
        guard loadingStack != url else { return }
        loadingStack = url
        let prefs = stackPrefs(url)
        Task {
            let stack = await StackLoader.load(url, prefs: prefs)
            loadingStack = nil
            showStack(stack, from: url, anchor: anchor)
        }
    }

    private func showStack(_ stack: DockFolder, from url: URL, anchor: PopoverAnchor) {
        dismiss(animated: false)
        let model = PopoverViewModel(folderID: stack.id, store: store, stack: stack)
        model.openFoldersWith = DevApp.with(bundleID: stackPrefs(url).openFoldersWith)
        let watcher = FileWatcher { [weak self, weak model] in
            guard let self, let model else { return }
            let prefs = self.stackPrefs(url)
            Task {
                let updated = await StackLoader.load(url, prefs: prefs)
                withAnimation(.spring(response: 0.32, dampingFraction: 0.8)) { model.stack = updated }
                model.loadRepoStatuses()
            }
        }
        watcher.watch(folders: [url])
        model.onEdit = { [weak self] in
            self?.dismiss()
            self?.openStackSettings(url)
        }
        model.onReveal = { [weak self] in
            self?.dismiss()
            NSWorkspace.shared.open(url)
        }
        present(model, anchor: anchor)
        stackWatcher = watcher
    }

    var isOpen: Bool { panel != nil }

    var isLauncherOpen: Bool { model?.folderID == LauncherCatalog.id }

    /// Fills in the launcher once pinned folders have been read in the background.
    func updateLauncher(_ catalog: DockFolder) {
        guard isLauncherOpen else { return }
        model?.stack = catalog
    }

    /// The hotkey launcher: every folder's items plus pinned real folders, searchable, centred on
    /// the screen with the pointer. Pressing the hotkey again closes it.
    func toggleLauncher(_ catalog: DockFolder) {
        if model?.folderID == catalog.id {
            dismiss()
            return
        }
        dismiss(animated: false)
        let model = PopoverViewModel(folderID: catalog.id, store: store, stack: catalog)
        model.onEdit = { [weak self] in
            self?.dismiss()
            self?.openEditor(nil)
        }
        present(model, anchor: PopoverAnchor(point: NSEvent.mouseLocation, edge: .center))
    }

    private func show(_ id: UUID, anchor: PopoverAnchor) {
        guard let folder = store.folder(id) else {
            NSSound.beep()
            return
        }
        let model = PopoverViewModel(folderID: id, store: store)
        model.onEdit = { [weak self] in
            self?.dismiss()
            self?.openEditor(id)
        }
        present(model, anchor: anchor)
    }

    private func present(_ model: PopoverViewModel, anchor: PopoverAnchor) {
        model.loadRepoStatuses()
        model.onDismiss = { [weak self] in self?.dismiss() }
        model.onQuickLook = { [weak self] url in self?.toggleQuickLook(url) }

        let size = PopoverLayout.size(columns: model.columns, rows: model.rows)
        let frame = anchor.frame(for: size)
        let panel = PopoverPanel(contentRect: frame)
        panel.keyHandler = { [weak model] event in model?.handleKey(event) ?? false }
        panel.previewSource = quickLook

        let bounds = NSRect(origin: .zero, size: size)
        let glass = NSVisualEffectView(frame: bounds)
        glass.material = .popover
        glass.blendingMode = .behindWindow
        glass.state = .active
        glass.maskImage = Self.roundedMask(radius: PopoverLayout.cornerRadius)
        glass.autoresizingMask = [.width, .height]
        glass.wantsLayer = true

        let host = NSHostingView(rootView: PopoverView(model: model))
        host.frame = bounds
        host.autoresizingMask = [.width, .height]
        glass.addSubview(host)

        let container = NSView(frame: bounds)
        container.wantsLayer = true
        container.addSubview(glass)
        panel.contentView = container

        self.panel = panel
        self.model = model
        panel.alphaValue = 0
        panel.makeKeyAndOrderFront(nil)
        panel.invalidateShadow()
        animateIn(glass, from: anchor.growthOrigin(in: frame), panel: panel)
        installMonitors()
    }

    func dismiss(animated: Bool = true) {
        guard let panel, let model else { return }
        lastClose = (model.folderID, Date())
        removeMonitors()
        stackWatcher?.stop()
        stackWatcher = nil
        defer { onClose() }
        self.panel = nil
        self.model = nil
        if let preview = QLPreviewPanel.sharedPreviewPanelExists() ? QLPreviewPanel.shared() : nil, preview.isVisible {
            preview.orderOut(nil)
        }
        guard animated, !Self.reduceMotion, let layer = panel.contentView?.subviews.first?.layer else {
            panel.orderOut(nil)
            return
        }
        let shrink = CABasicAnimation(keyPath: "transform")
        shrink.toValue = NSValue(caTransform3D: Self.scale(0.94, about: CGPoint(x: layer.bounds.midX, y: layer.bounds.midY), in: layer))
        shrink.duration = 0.14
        shrink.timingFunction = CAMediaTimingFunction(name: .easeIn)
        shrink.fillMode = .forwards
        shrink.isRemovedOnCompletion = false
        layer.add(shrink, forKey: "close")
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.14
            panel.animator().alphaValue = 0
        }, completionHandler: {
            panel.orderOut(nil)
        })
    }

    // MARK: Quick Look

    private func toggleQuickLook(_ url: URL) {
        guard let preview = QLPreviewPanel.shared() else { return }
        quickLook.url = url
        if preview.isVisible {
            preview.orderOut(nil)
        } else {
            preview.level = NSWindow.Level(rawValue: (panel?.level.rawValue ?? NSWindow.Level.floating.rawValue) + 1)
            preview.makeKeyAndOrderFront(nil)
            preview.reloadData()
        }
    }

    // MARK: Monitors

    private func installMonitors() {
        let clicks: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        if let global = NSEvent.addGlobalMonitorForEvents(matching: clicks, handler: { [weak self] _ in
            MainActor.assumeIsolated { self?.dismiss() }
        }) {
            monitors.append(global)
        }
        if let local = NSEvent.addLocalMonitorForEvents(matching: clicks, handler: { [weak self] event in
            MainActor.assumeIsolated {
                if let self, event.window !== self.panel, !(event.window is QLPreviewPanel) {
                    self.dismiss()
                }
            }
            return event
        }) {
            monitors.append(local)
        }
    }

    private func removeMonitors() {
        monitors.forEach(NSEvent.removeMonitor)
        monitors.removeAll()
    }

    // MARK: Animation

    private static var reduceMotion: Bool {
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    private func animateIn(_ view: NSView, from origin: CGPoint, panel: NSPanel) {
        NSAnimationContext.runAnimationGroup { context in
            context.duration = Self.reduceMotion ? 0.1 : 0.12
            panel.animator().alphaValue = 1
        }
        guard !Self.reduceMotion, let layer = view.layer else { return }
        let spring = CASpringAnimation(keyPath: "transform")
        spring.fromValue = NSValue(caTransform3D: Self.scale(0.86, about: origin, in: layer))
        spring.toValue = NSValue(caTransform3D: CATransform3DIdentity)
        spring.mass = 1
        spring.stiffness = 320
        spring.damping = 22
        spring.duration = spring.settlingDuration
        layer.add(spring, forKey: "open")
    }

    /// Scale about `point` (layer bounds coordinates), independent of the layer's anchorPoint.
    private static func scale(_ factor: CGFloat, about point: CGPoint, in layer: CALayer) -> CATransform3D {
        let dx = point.x - layer.anchorPoint.x * layer.bounds.width
        let dy = point.y - layer.anchorPoint.y * layer.bounds.height
        var transform = CATransform3DMakeTranslation(dx, dy, 0)
        transform = CATransform3DScale(transform, factor, factor, 1)
        return CATransform3DTranslate(transform, -dx, -dy, 0)
    }

    static func roundedMask(radius: CGFloat) -> NSImage {
        let edge = radius * 2 + 1
        let image = NSImage(size: NSSize(width: edge, height: edge), flipped: false) { rect in
            NSColor.black.setFill()
            NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
            return true
        }
        image.capInsets = NSEdgeInsets(top: radius, left: radius, bottom: radius, right: radius)
        image.resizingMode = .stretch
        return image
    }
}
