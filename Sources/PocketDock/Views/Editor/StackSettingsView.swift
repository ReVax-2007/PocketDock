import AppKit
import SwiftUI

/// Settings for a real directory in the dock (Downloads, OneDrive, a project folder).
struct StackSettingsView: View {
    let directory: URL
    let store: StackSettingsStore
    var removeFromDock: () -> Void

    @State private var preview: DockFolder?

    private var prefs: StackPreferences { store.prefs(for: directory) }

    var body: some View {
        Form {
            Section {
                HStack(spacing: 14) {
                    Group {
                        if prefs.display == .preview, let preview {
                            FolderIconView(folder: preview, size: 56)
                        } else {
                            Image(nsImage: NSWorkspace.shared.icon(forFile: directory.path))
                                .resizable()
                                .frame(width: 56, height: 56)
                        }
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(FileManager.default.displayName(atPath: directory.path))
                            .font(.title3.weight(.semibold))
                        Text((directory.path as NSString).abbreviatingWithTildeInPath)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    Spacer()
                    Button("Open in Finder") { NSWorkspace.shared.open(directory) }
                }
            }

            Section {
                Picker("Sort by", selection: binding(\.sort)) {
                    ForEach(StackPreferences.Sort.allCases) { Text($0.title).tag($0) }
                }
                Toggle("Folders first", isOn: binding(\.foldersFirst))
                Picker("Grid", selection: binding(\.grid)) {
                    ForEach(GridSize.allCases) { Text($0.label).tag($0) }
                }
                Picker("Open folders with", selection: binding(\.openFoldersWith)) {
                    Text("Finder").tag(String?.none)
                    ForEach(DevApp.installed) { Text($0.name).tag(Optional($0.bundleID)) }
                }
            } header: {
                Text("Contents")
            } footer: {
                Text("Clicking a folder inside opens it here; for a projects folder, pick your editor. Repositories show their branch and changes.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section("Appearance") {
                Picker("Show in dock as", selection: binding(\.display)) {
                    ForEach(StackPreferences.Display.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                LabeledContent("Tint") {
                    HStack(spacing: 8) {
                        TintSwatch(color: nil, selected: prefs.tint == nil) { store.update(directory) { $0.tint = nil } }
                        ForEach(RGBAColor.presets, id: \.self) { preset in
                            TintSwatch(color: preset, selected: prefs.tint == preset) { store.update(directory) { $0.tint = preset } }
                        }
                    }
                }
            }

            Section {
                Button("Remove from Dock", role: .destructive, action: removeFromDock)
            } footer: {
                Text("Removes the folder from the dock only. Nothing inside it is touched.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .task(id: prefs) { await loadPreview() }
        .frame(width: 480)
        .frame(minHeight: 470)
    }

    /// Read in the background whenever the settings change; the folder icon shows until it's ready.
    private func loadPreview() async {
        guard prefs.display == .preview else { preview = nil; return }
        var folder = await StackLoader.load(directory, prefs: prefs)
        folder.items = Array(folder.items.prefix(9))
        preview = folder
    }

    private func binding<Value>(_ keyPath: WritableKeyPath<StackPreferences, Value>) -> Binding<Value> {
        Binding(get: { prefs[keyPath: keyPath] },
                set: { value in store.update(directory) { $0[keyPath: keyPath] = value } })
    }
}
