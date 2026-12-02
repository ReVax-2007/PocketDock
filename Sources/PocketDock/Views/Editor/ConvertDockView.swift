import AppKit
import SwiftUI

/// Reviews the suggested folders for the apps in the Dock, then converts them in one step.
struct ConvertDockView: View {
    let vm: FoldersViewModel
    var close: () -> Void

    private enum Phase {
        case loading
        case review
        case done(backup: URL, folders: Int)
        case failed(String)
    }

    @State private var phase = Phase.loading
    @State private var groups: [DockConversion.Group] = []

    private var included: [DockConversion.Group] { groups.filter { $0.include } }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Convert Your Dock")
                    .font(.title2.weight(.semibold))
                Text("PocketDock groups the apps in your Dock into folders. Untick anything you'd rather keep as it is.")
                    .foregroundStyle(.secondary)
            }

            content
                .frame(maxWidth: .infinity, minHeight: 220, alignment: .top)

            footer
        }
        .padding(22)
        .frame(width: 560)
        .task { await load() }
    }

    @ViewBuilder
    private var content: some View {
        switch phase {
        case .loading:
            ProgressView("Looking at your Dock…")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .review where groups.isEmpty:
            Label("Your Dock doesn't have two or more apps of the same kind to group yet.", systemImage: "checkmark.circle")
                .foregroundStyle(.secondary)
        case .review:
            ScrollView {
                VStack(spacing: 8) {
                    ForEach($groups) { $group in GroupRow(group: $group) }
                }
            }
            .frame(maxHeight: 360)
        case .done(let backup, let folders):
            VStack(alignment: .leading, spacing: 10) {
                Label("Created \(folders) folder\(folders == 1 ? "" : "s") and put \(folders == 1 ? "it" : "them") in your Dock.",
                      systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                Text("Your previous Dock was saved first. To go back, run this in Terminal:")
                    .foregroundStyle(.secondary)
                Text("defaults import com.apple.dock \"\(backup.path)\" && killall Dock")
                    .font(.system(.caption, design: .monospaced))
                    .textSelection(.enabled)
                    .padding(8)
                    .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 6))
            }
        case .failed(let message):
            Label(message, systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
        }
    }

    @ViewBuilder
    private var footer: some View {
        HStack {
            if case .review = phase, !groups.isEmpty {
                Text("Apps that don't fit a group stay where they are.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            switch phase {
            case .review where !groups.isEmpty:
                Button("Cancel", action: close)
                    .keyboardShortcut(.cancelAction)
                Button("Create \(included.count) Folder\(included.count == 1 ? "" : "s")", action: convert)
                    .keyboardShortcut(.defaultAction)
                    .disabled(included.isEmpty)
            default:
                Button("Done", action: close)
                    .keyboardShortcut(.defaultAction)
            }
        }
    }

    private func load() async {
        groups = await vm.dockConversionPlan()
        phase = .review
    }

    private func convert() {
        do {
            let backup = try vm.convertDock(groups)
            phase = .done(backup: backup, folders: included.count)
        } catch {
            phase = .failed("The Dock couldn't be converted: \(error.localizedDescription) Nothing in your Dock was changed.")
        }
    }
}

private struct GroupRow: View {
    @Binding var group: DockConversion.Group

    var body: some View {
        HStack(spacing: 12) {
            Toggle("Include \(group.name)", isOn: $group.include)
                .labelsHidden()
            Image(systemName: group.symbol)
                .frame(width: 20)
                .foregroundStyle(.secondary)
            TextField("Folder name", text: $group.name)
                .textFieldStyle(.plain)
                .font(.body.weight(.medium))
                .frame(width: 150)
            HStack(spacing: -6) {
                ForEach(group.apps.prefix(7), id: \.self) { app in
                    Image(nsImage: NSWorkspace.shared.icon(forFile: app.path))
                        .resizable()
                        .frame(width: 30, height: 30)
                        .help(FileManager.default.displayName(atPath: app.path))
                }
            }
            Spacer()
            Text("\(group.apps.count) apps")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(10)
        .background(.quaternary.opacity(group.include ? 0.45 : 0.15), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .opacity(group.include ? 1 : 0.55)
    }
}
