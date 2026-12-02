import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct ItemCell: View {
    let item: FolderItem
    let index: Int
    @Bindable var model: PopoverViewModel
    @State private var hovering = false

    private var selected: Bool { model.showsSelection && model.selection == index }
    private var highlighted: Bool { hovering || selected }
    private var running: Bool { RunningApps.shared.isRunning(item) }

    var body: some View {
        VStack(spacing: 4) {
            ItemIconView(item: item)
                .frame(width: 58, height: 58)
                .scaleEffect(hovering && model.draggingID == nil ? 1.09 : 1)
                .shadow(color: .black.opacity(hovering ? 0.18 : 0), radius: 6, y: 3)
            Text(item.name)
                .font(.system(size: 11, weight: highlighted ? .semibold : .medium))
                .lineLimit(1)
                .truncationMode(.middle)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(Capsule().fill(.tint.opacity(highlighted ? 0.22 : 0)))
                .frame(maxWidth: PopoverLayout.cell.width - 4)
            if let repo = model.repoStatuses[item.location] {
                // Branch, ahead/behind, and an orange dot for uncommitted changes.
                HStack(spacing: 3) {
                    if repo.dirty {
                        Circle().fill(.orange).frame(width: 5, height: 5)
                    }
                    Text(repo.summary)
                        .font(.system(size: 9, weight: .medium, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                .frame(maxWidth: PopoverLayout.cell.width - 8)
                .help(repo.dirty ? "\(repo.branch) has uncommitted changes" : repo.branch)
                .transition(.opacity)
            } else {
                // Running indicator, like the dot under an open app in the Dock.
                Circle()
                    .fill(.primary.opacity(running ? 0.7 : 0))
                    .frame(width: 4, height: 4)
                    .animation(.easeOut(duration: 0.2), value: running)
            }
        }
        .frame(width: PopoverLayout.cell.width, height: PopoverLayout.cell.height)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(.tint.opacity(selected ? 0.16 : 0))
        )
        .opacity(model.draggingID == item.id ? 0.3 : item.isAvailable ? 1 : 0.45)
        .animation(.spring(response: 0.28, dampingFraction: 0.6), value: hovering)
        .animation(.spring(response: 0.25, dampingFraction: 0.8), value: selected)
        .overlay(
            DragSource(
                item: item,
                exportsFile: model.isStack,
                onClick: { model.launch(item) },
                onHover: { hovering = $0 },
                onDragStart: { model.dragStarted(item) },
                onDragEnd: { outside in
                    withAnimation(.spring(response: 0.32, dampingFraction: 0.8)) {
                        model.dragEnded(item, outsidePopover: outside)
                    }
                },
                menu: { contextMenu }
            )
        )
        .onDrop(of: [.pocketDockItem], delegate: ReorderDropDelegate(target: item, model: model))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(item.name + (running ? ", running" : "") + repoDescription + (item.isAvailable ? "" : ", missing"))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { model.launch(item) }
        .accessibilityAction(named: "Remove from folder") { model.remove(item) }
    }

    private var repoDescription: String {
        guard let repo = model.repoStatuses[item.location] else { return "" }
        return ", branch \(repo.branch)" + (repo.dirty ? ", uncommitted changes" : "")
    }

    private var contextMenu: NSMenu {
        let menu = NSMenu()
        menu.addItem(ClosureMenuItem("Open") { model.launch(item) })
        if item.kind != .web, let url = item.url, url.isPlainDirectory,
           let openIn = DevApp.openInMenuItem(for: url, after: { model.onDismiss() }) {
            menu.addItem(openIn)
        }
        if item.kind != .web {
            menu.addItem(ClosureMenuItem("Quick Look") { model.quickLook(item) })
            menu.addItem(ClosureMenuItem("Show in Finder") { model.revealInFinder(item) })
        }
        if !model.isReadOnly {
            menu.addItem(.separator())
            menu.addItem(ClosureMenuItem("Remove from Folder") { model.remove(item) })
        }
        return menu
    }
}

/// Live reorder: the dragged item takes the slot of whatever cell the pointer enters.
struct ReorderDropDelegate: DropDelegate {
    let target: FolderItem
    let model: PopoverViewModel

    func validateDrop(info: DropInfo) -> Bool {
        model.draggingID != nil && !model.isFiltering && !model.isReadOnly
    }

    func dropEntered(info: DropInfo) {
        guard let dragged = model.draggingID, dragged != target.id, !model.isFiltering else { return }
        withAnimation(.spring(response: 0.3, dampingFraction: 0.78)) {
            model.dragMoved(dragged, to: target.id)
        }
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        DropProposal(operation: .move)
    }

    func performDrop(info: DropInfo) -> Bool { true }
}

final class ClosureMenuItem: NSMenuItem {
    private let handler: () -> Void

    init(_ title: String, keyEquivalent: String = "", state: NSControl.StateValue = .off, handler: @escaping () -> Void) {
        self.handler = handler
        super.init(title: title, action: #selector(run), keyEquivalent: keyEquivalent)
        self.target = self
        self.state = state
    }

    required init(coder: NSCoder) { fatalError("init(coder:) is not used") }

    @objc private func run() { handler() }
}
