import AppKit
import SwiftUI

struct FolderEditorView: View {
    @Binding var folder: DockFolder
    let vm: FoldersViewModel
    @State private var linkText = ""

    private enum IconStyle: String, CaseIterable, Identifiable {
        case grid = "App Grid", symbol = "Symbol", emoji = "Emoji", image = "Image"
        var id: String { rawValue }
    }

    var body: some View {
        Form {
            Section { header }
            appearance
            if let rule = folder.rule { smartRule(rule) }
            items
            Section {
                Button("Delete Folder…", role: .destructive) { vm.confirmDelete(folder) }
            }
        }
        .formStyle(.grouped)
        .dropDestination(for: URL.self) { urls, _ in
            vm.store.addItems(urls, to: folder.id) > 0
        }
        .navigationTitle(folder.name)
    }

    // MARK: Header

    private var header: some View {
        HStack(alignment: .center, spacing: 18) {
            FolderIconView(folder: folder, size: 96)
                .animation(.spring(response: 0.35, dampingFraction: 0.75), value: folder.iconSignature)
            VStack(alignment: .leading, spacing: 10) {
                TextField("Folder name", text: $folder.name)
                    .textFieldStyle(.plain)
                    .font(.title2.weight(.semibold))
                    .labelsHidden()
                HStack(spacing: 8) {
                    let pinned = vm.isPinned(folder)
                    if pinned {
                        Button("Remove from Dock") { vm.togglePin(folder) }
                    } else {
                        Button("Add to Dock") { vm.togglePin(folder) }
                            .buttonStyle(.borderedProminent)
                    }
                    Button("Show in Finder") { vm.revealInFinder(folder) }
                    if pinned && vm.dock.needsDockRefresh {
                        Button("Update Dock Name") { vm.refreshDock() }
                            .help("The Dock relaunches to show the new name.")
                    }
                }
                .controlSize(.regular)
            }
        }
        .padding(.vertical, 6)
    }

    // MARK: Appearance

    private var appearance: some View {
        Section("Appearance") {
            Picker("Icon", selection: iconStyle) {
                ForEach(IconStyle.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)

            switch folder.icon {
            case .symbol(let name):
                LabeledContent("SF Symbol") {
                    HStack {
                        TextField("SF Symbol", text: symbolName, prompt: Text("star.fill"))
                            .labelsHidden()
                            .frame(maxWidth: 200)
                        if NSImage(systemSymbolName: name, accessibilityDescription: nil) == nil {
                            Text("Unknown symbol").font(.caption).foregroundStyle(.red)
                        }
                    }
                }
            case .emoji:
                LabeledContent("Emoji") {
                    HStack {
                        TextField("Emoji", text: emoji)
                            .labelsHidden()
                            .frame(width: 60)
                        Button("Emoji & Symbols") { NSApp.orderFrontCharacterPalette(nil) }
                    }
                }
            case .image:
                LabeledContent("Image") {
                    Button("Choose Image…") { _ = vm.chooseIconImage(for: folder.id) }
                }
            case .grid:
                EmptyView()
            }

            LabeledContent("Tint") {
                HStack(spacing: 8) {
                    TintSwatch(color: nil, selected: folder.tint == nil) { folder.tint = nil }
                    ForEach(RGBAColor.presets, id: \.self) { preset in
                        TintSwatch(color: preset, selected: folder.tint == preset) { folder.tint = preset }
                    }
                    ColorPicker("Custom tint", selection: tintColor, supportsOpacity: false)
                        .labelsHidden()
                }
            }

            Picker("Grid", selection: $folder.grid) {
                ForEach(GridSize.allCases) { Text($0.label).tag($0) }
            }
        }
    }

    // MARK: Items

    private var items: some View {
        Section {
            if folder.items.isEmpty {
                Text("Drag apps, files, folders or links here.")
                    .foregroundStyle(.secondary)
            }
            if folder.rule != nil {
                // The rule decides what's in a smart folder.
                ForEach(folder.items) { ItemRow(item: $0, remove: nil) }
            } else {
                ForEach(folder.items) { item in
                    ItemRow(item: item) { folder.items.removeAll { $0.id == item.id } }
                }
                .onMove { folder.items.move(fromOffsets: $0, toOffset: $1) }
                .onDelete { folder.items.remove(atOffsets: $0) }
                addControls
            }
        } header: {
            HStack {
                Text("Items")
                Spacer()
                Text("\(folder.items.count)").foregroundStyle(.secondary)
            }
        } footer: {
            Text(folder.rule == nil ? "Drag to reorder. In the Dock popover, drag an item out to remove it."
                                    : "Kept up to date by the smart folder rule.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private var addControls: some View {
            HStack {
                Button("Add Apps or Files…") { vm.chooseFiles(into: folder.id) }
                Menu("Quick Add") {
                    ForEach(AppTemplate.all) { template in
                        Button { vm.add(template, to: folder.id) } label: { Label(template.name, systemImage: template.symbol) }
                    }
                }
                .fixedSize()
                Spacer()
            }
            HStack {
                TextField("Link", text: $linkText, prompt: Text("example.com"))
                    .labelsHidden()
                    .onSubmit(addLink)
                Button("Add Link", action: addLink)
                    .disabled(FolderItem.link(from: linkText) == nil)
            }
    }

    // MARK: Smart folder

    private enum RuleKind: String, CaseIterable, Identifiable {
        case category = "Category", name = "Name Contains", recent = "Recently Used"
        var id: String { rawValue }
    }

    private func smartRule(_ rule: SmartRule) -> some View {
        Section {
            Picker("Contains", selection: Binding<RuleKind> {
                switch rule {
                case .category: .category
                case .nameContains: .name
                case .recentlyUsed: .recent
                }
            } set: { kind in
                switch kind {
                case .category: vm.setRule(.category(templateID: AppTemplate.all[0].id), for: folder.id)
                case .name: vm.setRule(.nameContains(""), for: folder.id)
                case .recent: vm.setRule(.recentlyUsed(count: 12), for: folder.id)
                }
            }) {
                ForEach(RuleKind.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)

            switch rule {
            case .category(let id):
                Picker("Category", selection: Binding(get: { id }, set: { vm.setRule(.category(templateID: $0), for: folder.id) })) {
                    ForEach(AppTemplate.all) { Label($0.name, systemImage: $0.symbol).tag($0.id) }
                }
            case .nameContains(let text):
                TextField("Name or bundle ID contains", text: Binding(get: { text }, set: { vm.setRule(.nameContains($0), for: folder.id) }),
                          prompt: Text("Adobe, JetBrains, Microsoft…"))
            case .recentlyUsed(let count):
                Stepper("\(count) apps", value: Binding(get: { count }, set: { vm.setRule(.recentlyUsed(count: $0), for: folder.id) }),
                        in: 4...40, step: 1)
            }

            Button("Convert to Regular Folder") { vm.setRule(nil, for: folder.id) }
        } header: {
            Label("Smart Folder", systemImage: "sparkles")
        } footer: {
            Text(rule.dependsOnUsage ? "Updates as you open apps." : "Updates when apps are installed or removed.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private func addLink() {
        guard let item = FolderItem.link(from: linkText) else { return }
        vm.store.addItems([item], to: folder.id)
        linkText = ""
    }

    // MARK: Bindings

    private var iconStyle: Binding<IconStyle> {
        Binding {
            switch folder.icon {
            case .grid: .grid
            case .symbol: .symbol
            case .emoji: .emoji
            case .image: .image
            }
        } set: { style in
            switch style {
            case .grid: folder.icon = .grid
            case .symbol: folder.icon = .symbol("star.fill")
            case .emoji: folder.icon = .emoji("📁")
            case .image: _ = vm.chooseIconImage(for: folder.id)
            }
        }
    }

    private var symbolName: Binding<String> {
        Binding {
            if case .symbol(let name) = folder.icon { return name }
            return ""
        } set: { folder.icon = .symbol($0.trimmingCharacters(in: .whitespaces)) }
    }

    /// Keeps a single grapheme so the icon never overflows.
    private var emoji: Binding<String> {
        Binding {
            if case .emoji(let value) = folder.icon { return value }
            return ""
        } set: { folder.icon = .emoji($0.last.map(String.init) ?? "") }
    }

    private var tintColor: Binding<Color> {
        Binding {
            (folder.tint ?? .neutral).color
        } set: { folder.tint = RGBAColor($0) }
    }
}

struct TintSwatch: View {
    let color: RGBAColor?
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Circle()
                .fill((color ?? .neutral).color)
                .overlay {
                    if color == nil {
                        Image(systemName: "slash.circle").font(.system(size: 10)).foregroundStyle(.secondary)
                    }
                }
                .overlay(Circle().strokeBorder(.primary.opacity(selected ? 0.8 : 0.12), lineWidth: selected ? 2 : 1))
                .frame(width: 20, height: 20)
        }
        .buttonStyle(PressableButtonStyle())
        .accessibilityLabel(color == nil ? "No tint" : "Tint color")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

private struct ItemRow: View {
    let item: FolderItem
    /// Nil in smart folders, whose items the rule decides.
    let remove: (() -> Void)?

    var body: some View {
        HStack(spacing: 10) {
            ItemIconView(item: item)
                .frame(width: 28, height: 28)
            VStack(alignment: .leading, spacing: 1) {
                Text(item.name).lineLimit(1)
                Text(item.kind == .web ? item.location : (item.location as NSString).abbreviatingWithTildeInPath)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer()
            if !item.isAvailable {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                    .help("This item no longer exists at its saved location.")
            }
            if let remove {
                Button(action: remove) {
                    Image(systemName: "minus.circle.fill").foregroundStyle(.secondary)
                }
                .buttonStyle(.borderless)
                .help("Remove from Folder")
                .accessibilityLabel("Remove \(item.name)")
            }
        }
        .contextMenu {
            if item.kind != .web, let url = item.url {
                Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
            }
            if let remove {
                Button("Remove from Folder", role: .destructive, action: remove)
            }
        }
    }
}
