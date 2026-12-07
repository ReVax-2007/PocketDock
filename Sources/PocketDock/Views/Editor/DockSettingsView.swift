import SwiftUI

/// Settings for PocketDock's own dock, laid out like System Settings › Desktop & Dock.
struct DockSettingsView: View {
    let settings: DockBarSettings
    let vm: FoldersViewModel

    var body: some View {
        Form {
            Section {
                Toggle("Use PocketDock as Dock", isOn: Binding(get: { vm.replacesSystemDock },
                                                                set: { _ in vm.toggleDockReplacement() }))
            } footer: {
                Text("Hides the macOS Dock and shows PocketDock's instead. The macOS Dock comes back when you turn this off or quit PocketDock. Press ⌃⌥D to use the dock from the keyboard: arrows to move, Return to open, ⇧F10 for the menu, Esc to leave.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Dock") {
                LabeledContent("Size") {
                    Slider(value: binding(\.iconSize), in: DockBarPreferences.sizeRange) {
                        EmptyView()
                    } minimumValueLabel: {
                        Text("Small").font(.caption)
                    } maximumValueLabel: {
                        Text("Large").font(.caption)
                    }
                }
                Toggle("Magnification", isOn: binding(\.magnify))
                LabeledContent("Magnified size") {
                    Slider(value: binding(\.magnifiedSize), in: settings.prefs.iconSize...DockBarPreferences.sizeRange.upperBound) {
                        EmptyView()
                    } minimumValueLabel: {
                        Text("Off").font(.caption)
                    } maximumValueLabel: {
                        Text("Max").font(.caption)
                    }
                }
                .disabled(!settings.prefs.magnify)
                Picker("Position on screen", selection: binding(\.position)) {
                    ForEach(DockBarPreferences.Position.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                Picker("Show dock on", selection: binding(\.display)) {
                    ForEach(DockBarPreferences.Display.allCases) { Text($0.title).tag($0) }
                }
                Toggle("Automatically hide and show the Dock", isOn: binding(\.autoHide))
                Toggle("Show open apps that aren't in the Dock", isOn: binding(\.showOpenApps))
            }

            Section {
                Picker("Launcher shortcut", selection: Binding(get: { settings.launcherShortcut },
                                                              set: { settings.setLauncherShortcut($0) })) {
                    ForEach(LauncherShortcut.allCases) { Text($0.title).tag($0) }
                }
                Picker("Folder shortcuts", selection: Binding(get: { settings.folderShortcuts },
                                                             set: { settings.setFolderShortcuts($0) })) {
                    ForEach(FolderShortcuts.allCases) { Text($0.title).tag($0) }
                }
            } footer: {
                Text("The launcher searches every folder, pinned folder and app. Folder shortcuts open your first nine folders, in the editor's order.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section {
                Button("Add Folder to Dock…") { vm.addFoldersToDock() }
            } footer: {
                Text("Pin project directories next to Downloads. Click one in the dock and use ≡ for its sort, grid and look.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(width: 460)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func binding<Value>(_ keyPath: WritableKeyPath<DockBarPreferences, Value>) -> Binding<Value> {
        Binding(get: { settings.prefs[keyPath: keyPath] },
                set: { value in settings.update { $0[keyPath: keyPath] = value } })
    }
}
