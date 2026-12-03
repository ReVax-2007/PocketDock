import AppKit
import Observation
import SwiftUI

@MainActor @Observable
final class EditorSelection {
    var folderID: UUID?
}

struct EditorView: View {
    let vm: FoldersViewModel
    @Bindable var selection: EditorSelection
    let dockSettings: DockBarSettings

    var body: some View {
        NavigationSplitView {
            List(selection: $selection.folderID) {
                ForEach(Array(vm.store.folders.enumerated()), id: \.element.id) { index, folder in
                    HStack(spacing: 8) {
                        FolderIconView(folder: folder, size: 24)
                        Text(folder.name).lineLimit(1)
                        if folder.rule != nil {
                            Image(systemName: "sparkles")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .help("Smart folder: \(folder.rule!.summary)")
                        }
                        Spacer()
                        if let shortcut = dockSettings.folderShortcuts.label(for: index) {
                            Text(shortcut)
                                .font(.caption.monospaced())
                                .foregroundStyle(.tertiary)
                                .help("Press \(shortcut) anywhere to open this folder")
                        }
                        if vm.isPinned(folder) {
                            Image(systemName: "dock.rectangle")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .help("In the Dock")
                        }
                    }
                    .tag(folder.id)
                    .contextMenu {
                        Button(vm.isPinned(folder) ? "Remove from Dock" : "Add to Dock") { vm.togglePin(folder) }
                        Button("Delete…", role: .destructive) { vm.confirmDelete(folder) }
                    }
                }
            }
            .navigationSplitViewColumnWidth(min: 190, ideal: 220)
            .toolbar {
                ToolbarItem {
                    Menu {
                        Button("Empty Folder") { vm.newFolder() }
                        Section("From Installed Apps") {
                            ForEach(AppTemplate.all) { template in
                                Button { vm.newFolder(from: template) } label: { Label(template.name, systemImage: template.symbol) }
                            }
                        }
                        Section("Smart Folder (updates itself)") {
                            Button { vm.newSmartFolder(.recentlyUsed(count: 12), name: "Recent Apps") } label: {
                                Label("Recently Used Apps", systemImage: "clock")
                            }
                            Button { vm.newSmartFolder(.nameContains(""), name: "Smart Folder") } label: {
                                Label("Apps Whose Name Contains…", systemImage: "textformat")
                            }
                            Menu("All Apps in a Category") {
                                ForEach(AppTemplate.all) { template in
                                    Button { vm.newSmartFolder(.category(templateID: template.id), name: "All \(template.name)") } label: {
                                        Label(template.name, systemImage: template.symbol)
                                    }
                                }
                            }
                        }
                    } label: {
                        Label("New Folder", systemImage: "plus")
                    } primaryAction: {
                        vm.newFolder()
                    }
                    .help("New Folder (click and hold for templates)")
                }
            }
        } detail: {
            if let id = selection.folderID, let binding = vm.store.binding(id) {
                FolderEditorView(folder: binding, vm: vm)
                    .id(id)
            } else {
                EmptyEditorView(vm: vm)
            }
        }
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 0) {
                if let message = vm.store.saveError {
                    HStack {
                        Label(message, systemImage: "exclamationmark.octagon.fill")
                            .foregroundStyle(.red)
                        Spacer()
                        Button("Try Again") { vm.store.retrySave() }
                    }
                    .font(.callout)
                    .padding(10)
                    .background(.red.opacity(0.12))
                }
                if let message = vm.store.loadError {
                    Label(message, systemImage: "exclamationmark.triangle.fill")
                        .font(.callout)
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(.orange.opacity(0.15))
                }
            }
        }
    }
}

private struct EmptyEditorView: View {
    let vm: FoldersViewModel

    var body: some View {
        VStack(spacing: 18) {
            Image(systemName: "square.grid.2x2")
                .font(.system(size: 44, weight: .light))
                .foregroundStyle(.secondary)
            Text(vm.store.folders.isEmpty ? "Create your first Dock folder" : "Select a folder")
                .font(.title2.weight(.semibold))
            if vm.store.folders.isEmpty {
                Text("Turn the apps in your Dock into folders, start empty and drag apps in, or fill one from what's installed.")
                    .foregroundStyle(.secondary)
                HStack {
                    Button("Convert My Dock…") { vm.showConvertDock() }
                        .buttonStyle(.borderedProminent)
                    Button("New Empty Folder") { vm.newFolder() }
                    Menu("From Installed Apps") {
                        ForEach(AppTemplate.all) { template in
                            Button { vm.newFolder(from: template) } label: { Label(template.name, systemImage: template.symbol) }
                        }
                    }
                    .fixedSize()
                }
                .controlSize(.large)
            }
        }
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
