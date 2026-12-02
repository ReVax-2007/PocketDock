import SwiftUI
import UniformTypeIdentifiers

extension UTType {
    static let pocketDockItem = UTType(exportedAs: "com.pocketdock.item", conformingTo: .data)
}

struct PopoverView: View {
    @Bindable var model: PopoverViewModel
    @FocusState private var searchFocused: Bool
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        if let folder = model.folder {
            content(folder)
        }
    }

    private func content(_ folder: DockFolder) -> some View {
        let shape = RoundedRectangle(cornerRadius: PopoverLayout.cornerRadius, style: .continuous)
        return VStack(spacing: 8) {
            header(folder)
                .frame(height: PopoverLayout.header)
                .padding(.horizontal, PopoverLayout.padding)
            grid(folder)
                .frame(height: PopoverLayout.gridHeight(rows: model.rows))
            Group {
                if let notice = model.undoNotice { undoBar(notice) } else { pageDots }
            }
            .frame(height: PopoverLayout.footer)
            .animation(.easeOut(duration: 0.2), value: model.undoNotice)
        }
        .padding(.top, PopoverLayout.padding)
        .padding(.bottom, PopoverLayout.padding / 2)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(shape.fill((folder.tint?.color ?? .clear).opacity(colorScheme == .dark ? 0.14 : 0.10)))
        .overlay(shape.strokeBorder(innerBorder, lineWidth: 1))
        .tint(folder.tint?.color ?? .accentColor)
        .dropDestination(for: URL.self) { urls, _ in
            guard !model.isReadOnly else { return false }
            return withAnimation(.spring(response: 0.32, dampingFraction: 0.8)) {
                model.store.addItems(urls, to: folder.id) > 0
            }
        }
        .onAppear { searchFocused = true }
        .onChange(of: model.query) { model.queryChanged() }
    }

    private var innerBorder: LinearGradient {
        let top = colorScheme == .dark ? Color.white.opacity(0.22) : Color.white.opacity(0.75)
        let bottom = colorScheme == .dark ? Color.white.opacity(0.06) : Color.black.opacity(0.06)
        return LinearGradient(colors: [top, bottom], startPoint: .top, endPoint: .bottom)
    }

    // MARK: Header

    private func header(_ folder: DockFolder) -> some View {
        HStack(spacing: 10) {
            Text(folder.name)
                .font(.system(size: 15, weight: .semibold))
                .lineLimit(1)
            Spacer(minLength: 8)
            HStack(spacing: 5) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                TextField(model.folderID == LauncherCatalog.id ? "Search folders" : "Filter", text: $model.query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))
                    .focused($searchFocused)
                    .accessibilityLabel("Filter items")
            }
            .padding(.horizontal, 9)
            .frame(width: 128, height: 26)
            .background(.primary.opacity(0.06), in: Capsule())
            if let reveal = model.onReveal {
                Button(action: reveal) {
                    Image(systemName: "folder")
                        .font(.system(size: 13, weight: .medium))
                        .frame(width: 26, height: 26)
                        .contentShape(Rectangle())
                }
                .buttonStyle(PressableButtonStyle())
                .foregroundStyle(.secondary)
                .help("Open in Finder")
                .accessibilityLabel("Open in Finder")
            }
            Button(action: model.onEdit) {
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 13, weight: .medium))
                    .frame(width: 26, height: 26)
                    .contentShape(Rectangle())
            }
            .buttonStyle(PressableButtonStyle())
            .foregroundStyle(.secondary)
            .help(model.folderID == LauncherCatalog.id ? "Edit Folders (⌘,)" : model.isStack ? "Folder Settings (⌘,)" : "Edit Folder (⌘,)")
            .accessibilityLabel("Edit folder")
        }
    }

    // MARK: Grid

    @ViewBuilder
    private func grid(_ folder: DockFolder) -> some View {
        let pages = model.pages
        if pages.isEmpty {
            emptyState(filtering: model.isFiltering)
        } else {
            ScrollView(.horizontal) {
                LazyHStack(spacing: 0) {
                    ForEach(pages.indices, id: \.self) { index in
                        page(pages[index], offset: index * model.perPage, columns: model.columns)
                            .containerRelativeFrame(.horizontal)
                            .id(index)
                    }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.paging)
            .scrollPosition(id: $model.page)
            .scrollIndicators(.never)
        }
    }

    private func page(_ items: [FolderItem], offset: Int, columns: Int) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.fixed(PopoverLayout.cell.width), spacing: PopoverLayout.columnSpacing), count: columns),
                  spacing: PopoverLayout.rowSpacing) {
            ForEach(Array(items.enumerated()), id: \.element.id) { position, item in
                ItemCell(item: item, index: offset + position, model: model)
                    .transition(.scale(scale: 0.3).combined(with: .opacity))
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
    }

    private func emptyState(filtering: Bool) -> some View {
        VStack(spacing: 10) {
            Image(systemName: filtering ? "magnifyingglass" : "tray.and.arrow.down")
                .font(.system(size: 26, weight: .light))
                .foregroundStyle(.tertiary)
            Text(filtering ? "No items match “\(model.query)”" : "Drop apps, files or links here")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(.primary.opacity(filtering ? 0 : 0.12), style: StrokeStyle(lineWidth: 1, dash: [5, 4]))
        )
        .padding(.horizontal, PopoverLayout.padding)
    }

    // MARK: Undo

    private func undoBar(_ notice: String) -> some View {
        HStack(spacing: 10) {
            Text(notice)
                .lineLimit(1)
                .truncationMode(.middle)
                .foregroundStyle(.secondary)
            Button("Undo", action: model.undo)
                .buttonStyle(.plain)
                .fontWeight(.semibold)
                .foregroundStyle(.tint)
                .help("Undo (⌘Z)")
        }
        .font(.system(size: 11))
        .padding(.horizontal, 10)
        .padding(.vertical, 3)
        .background(.primary.opacity(0.07), in: Capsule())
        .transition(.opacity.combined(with: .move(edge: .bottom)))
    }

    // MARK: Paging

    @ViewBuilder
    private var pageDots: some View {
        let count = model.pages.count
        if count > 1 {
            HStack(spacing: 8) {
                ForEach(0..<count, id: \.self) { index in
                    Circle()
                        .fill(.primary.opacity(index == (model.page ?? 0) ? 0.75 : 0.2))
                        .frame(width: 6, height: 6)
                        .padding(3)
                        .contentShape(Circle())
                        .onTapGesture {
                            withAnimation(.spring(response: 0.4, dampingFraction: 0.86)) { model.page = index }
                        }
                        .accessibilityLabel("Page \(index + 1) of \(count)")
                        .accessibilityAddTraits(.isButton)
                }
            }
            .animation(.easeOut(duration: 0.2), value: model.page)
        } else {
            Color.clear
        }
    }
}

/// Steps down on press, springs back on release.
struct PressableButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.9 : 1)
            .animation(.spring(response: 0.2, dampingFraction: 0.6), value: configuration.isPressed)
    }
}
