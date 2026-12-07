import AppKit
import Foundation
import ImageIO
import Testing
@testable import PocketDock

@MainActor
struct FolderStoreTests {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("pocketdock-tests-\(UUID().uuidString)")

    @Test func persistsDedupesAndReorders() throws {
        let file = dir.appendingPathComponent("folders.json")
        let store = FolderStore(fileURL: file)
        let folder = store.createFolder(name: "Dev")
        let a = URL(fileURLWithPath: "/System/Applications/Notes.app")
        let b = URL(fileURLWithPath: "/System/Applications/Calendar.app")
        #expect(store.addItems([a, b, a], to: folder.id) == 2)
        #expect(store.addItems([a], to: folder.id) == 0)

        let items = store.folder(folder.id)!.items
        #expect(items.map(\.name) == ["Notes", "Calendar"])
        #expect(items[0].kind == .app)

        store.moveItem(items[1].id, in: folder.id, to: items[0].id)
        #expect(store.folder(folder.id)!.items.map(\.name) == ["Calendar", "Notes"])

        let reloaded = FolderStore(fileURL: file)
        #expect(reloaded.folders == store.folders)
    }

    @Test func unreadableFileIsKeptAside() throws {
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let file = dir.appendingPathComponent("folders.json")
        try Data("not json".utf8).write(to: file)
        let store = FolderStore(fileURL: file)
        #expect(store.folders.isEmpty)
        #expect(store.loadError != nil)
        let kept = try FileManager.default.contentsOfDirectory(atPath: dir.path).filter { $0.contains("unreadable") }
        #expect(kept.count == 1)
    }

    @Test func importMergesByID() throws {
        let store = FolderStore(fileURL: dir.appendingPathComponent("a.json"))
        let existing = store.createFolder(name: "Old")
        var renamed = existing
        renamed.name = "Renamed"
        let fresh = DockFolder(name: "New")
        let data = try JSONEncoder().encode([renamed, fresh])
        let imported = try store.importData(data)
        #expect(imported.count == 2)
        #expect(store.folders.map(\.name) == ["Renamed", "New"])
    }

    @Test func linkParsing() {
        #expect(FolderItem.link(from: "example.com")?.location == "https://example.com")
        #expect(FolderItem.link(from: "https://apple.com/mac")?.name == "apple.com")
        #expect(FolderItem.link(from: "javascript:alert(1)") == nil)
        #expect(FolderItem.link(from: "  ") == nil)
    }

    @Test func iconSignatureIgnoresItemsPastNine() {
        var folder = DockFolder(name: "X")
        folder.items = (0..<12).map { FolderItem(url: URL(fileURLWithPath: "/tmp/\($0)")) }
        let before = folder.iconSignature
        folder.items[11].location = "/tmp/changed"
        #expect(folder.iconSignature == before)
        folder.items[0].location = "/tmp/changed"
        #expect(folder.iconSignature != before)
    }
}

struct DockPinServiceTests {
    @Test func addReplaceRemoveInScratchDomain() {
        let pins = DockPinService(domain: "com.pocketdock.tests.\(UUID().uuidString)")
        let a = URL(fileURLWithPath: "/tmp/A.app")
        let b = URL(fileURLWithPath: "/tmp/B.app")
        pins.add(a, label: "A", bundleID: "x.a")
        pins.add(a, label: "A", bundleID: "x.a")
        #expect(pins.contains(a))
        #expect(pins.replace(a, with: b, label: "B", bundleID: "x.a"))
        #expect(!pins.contains(a) && pins.contains(b))
        #expect(pins.remove(b))
        #expect(!pins.contains(b))
    }
}

@MainActor
struct IconAndBundleTests {
    @Test func icnsContainsAllSizes() throws {
        var folder = DockFolder(name: "Apps")
        folder.items = ["Notes", "Calendar", "Maps", "Music", "Photos"].map {
            FolderItem(url: URL(fileURLWithPath: "/System/Applications/\($0).app"))
        }
        folder.tint = RGBAColor.presets[1]
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).icns")
        try IconCompositor.writeICNS(for: folder, to: url)
        let source = try #require(CGImageSourceCreateWithURL(url as CFURL, nil))
        let widths = (0..<CGImageSourceGetCount(source)).compactMap {
            (CGImageSourceCopyPropertiesAtIndex(source, $0, nil) as? [CFString: Any])?[kCGImagePropertyPixelWidth] as? Int
        }
        #expect(Set(widths).isSuperset(of: [16, 32, 128, 256, 512, 1024]))
    }

    @Test func helperBundleIsGeneratedAndRenamed() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("helpers-\(UUID().uuidString)")
        let launcher = FileManager.default.temporaryDirectory.appendingPathComponent("launcher-\(UUID().uuidString)")
        try Data("#!/bin/sh\n".utf8).write(to: launcher)
        var folder = DockFolder(name: "Dev/Tools")
        let service = DockHelperService(root: root,
                                        pins: DockPinService(domain: "com.pocketdock.tests.\(UUID().uuidString)"),
                                        launcherSource: launcher,
                                        folderLookup: { _ in nil })
        let bundle = try service.sync(folder)
        #expect(bundle.lastPathComponent == "Dev-Tools.app")
        let info = try #require(NSDictionary(contentsOf: bundle.appendingPathComponent("Contents/Info.plist")))
        #expect(info["PDFolderID"] as? String == folder.id.uuidString)
        #expect(info["LSUIElement"] as? Bool == true)
        #expect(FileManager.default.isExecutableFile(atPath: bundle.appendingPathComponent("Contents/MacOS/FolderLauncher").path))
        #expect(FileManager.default.fileExists(atPath: bundle.appendingPathComponent("Contents/Resources/FolderIcon.icns").path))
        #expect(FileManager.default.fileExists(atPath: bundle.appendingPathComponent("Icon\r").path))
        #expect(!FileManager.default.fileExists(atPath: bundle.appendingPathComponent("Contents/_CodeSignature").path))

        folder.name = "Tools"
        let renamed = try service.sync(folder)
        #expect(renamed.lastPathComponent == "Tools.app")
        #expect(!FileManager.default.fileExists(atPath: bundle.path))

        service.remove(folder.id)
        #expect(service.existingBundle(for: folder.id) == nil)
    }
}

struct PopoverAnchorTests {
    @Test func staysOnScreenAndAboveBottomDock() throws {
        let screen = try #require(NSScreen.main)
        let size = CGSize(width: 300, height: 380)
        let point = NSPoint(x: screen.frame.maxX - 5, y: screen.frame.minY + 20)
        let frame = PopoverAnchor(point: point, edge: .bottom).frame(for: size)
        #expect(screen.visibleFrame.contains(frame))
        #expect(frame.minY >= point.y)
    }
}

@MainActor
struct RunningAppsTests {
    @Test func detectsRunningAppsOnly() {
        let finder = FolderItem(url: URL(fileURLWithPath: "/System/Library/CoreServices/Finder.app"))
        let missing = FolderItem(url: URL(fileURLWithPath: "/Applications/Not A Real App.app"))
        let link = FolderItem.link(from: "example.com")!
        #expect(RunningApps.shared.isRunning(finder))
        #expect(!RunningApps.shared.isRunning(missing))
        #expect(!RunningApps.shared.isRunning(link))
    }
}

struct SystemDockHiderTests {
    @Test func hidesThenRestoresExactOriginals() throws {
        let domain = "com.pocketdock.tests.dock.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: "com.pocketdock.tests.saved.\(UUID().uuidString)"))
        var restarts = 0
        let hider = SystemDockHider(domain: domain, store: defaults, restartDock: { restarts += 1 })
        func read(_ key: String) -> Any? {
            CFPreferencesAppSynchronize(domain as CFString)
            return CFPreferencesCopyAppValue(key as CFString, domain as CFString)
        }
        CFPreferencesSetAppValue("autohide" as CFString, false as CFPropertyList, domain as CFString)
        CFPreferencesAppSynchronize(domain as CFString)

        hider.hide()
        #expect(hider.isHiding)
        #expect(read("autohide") as? Bool == true)
        #expect((read("autohide-delay") as? NSNumber)?.doubleValue == 1000)
        hider.hide() // already applied: saved originals kept, no second Dock restart
        #expect(restarts == 1)

        hider.restore()
        #expect(!hider.isHiding)
        #expect(read("autohide") as? Bool == false)
        #expect(read("autohide-delay") == nil)
        #expect(restarts == 2)
    }
}

@MainActor
struct RunningDotTests {
    @Test func runningStateChangesHelperIcon() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("helpers-\(UUID().uuidString)")
        let launcher = FileManager.default.temporaryDirectory.appendingPathComponent("launcher-\(UUID().uuidString)")
        try Data("#!/bin/sh\n".utf8).write(to: launcher)
        var running = false
        let folder = DockFolder(name: "Apps")
        let service = DockHelperService(root: root,
                                        pins: DockPinService(domain: "com.pocketdock.tests.\(UUID().uuidString)"),
                                        launcherSource: launcher,
                                        isFolderRunning: { _ in running },
                                        folderLookup: { _ in nil })
        let bundle = try service.sync(folder)
        let plist = bundle.appendingPathComponent("Contents/Info.plist")
        #expect((NSDictionary(contentsOf: plist)?["PDIconSignature"] as? String)?.hasSuffix("-running") == false)
        running = true
        try service.sync(folder)
        #expect((NSDictionary(contentsOf: plist)?["PDIconSignature"] as? String)?.hasSuffix("-running") == true)
        service.remove(folder.id)
    }
}

struct DockBarGeometryTests {
    private func elements(_ count: Int) -> [DockElement] {
        (0..<count).map { .tile(DockTile(id: "t\($0)", kind: .trash, title: "\($0)", running: false)) }
    }

    @Test func restLayoutHasNoMagnification() {
        let geometry = DockBarGeometry(elements: elements(5), base: 48, large: 96)
        let layout = geometry.layout(hover: nil)
        #expect(layout.sizes.allSatisfy { $0 == 48 })
        #expect(layout.start == 0 && layout.end == geometry.restLength)
    }

    @Test func hoveredIconGrowsAndStaysUnderPointer() {
        let geometry = DockBarGeometry(elements: elements(7), base: 48, large: 96)
        let pointer = geometry.restCenters[3]
        let layout = geometry.layout(hover: pointer)
        #expect(abs(layout.sizes[3] - 96) < 0.01)
        #expect(layout.sizes[2] < layout.sizes[3] && layout.sizes[2] > 48)
        #expect(abs(layout.centers[3] - pointer) < 1)
        #expect(geometry.tileIndex(at: pointer, in: layout) == 3)
        #expect(layout.end - layout.start > geometry.restLength)
    }

    @Test func separatorsAreNotHit() {
        let items: [DockElement] = elements(2) + [.separator(1)] + elements(1)
        let geometry = DockBarGeometry(elements: items, base: 48, large: 48)
        #expect(geometry.tileIndex(at: geometry.restCenters[2], in: geometry.layout(hover: nil)) == nil)
    }
}

struct StackAndSettingsTests {
    @Test func stackListsNewestFirstWithStableID() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("stack-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try Data().write(to: dir.appendingPathComponent("old.txt"))
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSinceNow: -3600)],
                                              ofItemAtPath: dir.appendingPathComponent("old.txt").path)
        try Data().write(to: dir.appendingPathComponent("new.txt"))
        try Data().write(to: dir.appendingPathComponent(".hidden"))
        let stack = StackLoader.folder(for: dir)
        #expect(stack.items.count == 2)
        #expect(stack.id == StackLoader.folder(for: dir).id)
    }

    @MainActor @Test func settingsClampAndPersist() throws {
        let defaults = try #require(UserDefaults(suiteName: "com.pocketdock.tests.settings.\(UUID().uuidString)"))
        let settings = DockBarSettings(defaults: defaults)
        settings.update { $0.iconSize = 500; $0.magnifiedSize = 10; $0.position = .left }
        #expect(settings.prefs.iconSize == 128)
        #expect(settings.prefs.magnifiedSize == 128)
        #expect(DockBarSettings(defaults: defaults).prefs.position == .left)
    }

    @Test func readsAndRemovesPinnedOthers() {
        let domain = "com.pocketdock.tests.others.\(UUID().uuidString)"
        let entry: [String: Any] = ["tile-type": "directory-tile",
                                    "tile-data": ["file-data": ["_CFURLString": "file:///Users/test/Downloads/", "_CFURLStringType": 15]]]
        CFPreferencesSetAppValue("persistent-others" as CFString, [entry] as CFArray, domain as CFString)
        CFPreferencesAppSynchronize(domain as CFString)
        let pins = DockPinService(domain: domain)
        #expect(pins.pinnedOthers().map(\.path) == ["/Users/test/Downloads"])
        #expect(pins.removeOther(URL(fileURLWithPath: "/Users/test/Downloads")))
        #expect(pins.pinnedOthers().isEmpty)
    }
}

struct DockBarFitTests {
    @Test func shrinksIconsToFitScreen() {
        let items: [DockElement] = (0..<20).map { .tile(DockTile(id: "t\($0)", kind: .trash, title: "", running: false)) }
            + [.separator(1)]
        var prefs = DockBarPreferences()
        prefs.iconSize = 64
        let roomy = DockBarGeometry.fitted(elements: items, prefs: prefs, available: 5000)
        #expect(roomy.base == 64)
        let tight = DockBarGeometry.fitted(elements: items, prefs: prefs, available: 940)
        #expect(tight.base < 64)
        #expect(tight.restLength <= 940)
    }
}

struct TileAnchorTests {
    @Test func rightDockPopoverClearsTheBarAndCentresOnTile() throws {
        let screen = try #require(NSScreen.main)
        let point = NSPoint(x: screen.frame.maxX - 40, y: screen.visibleFrame.midY)
        let size = CGSize(width: 300, height: 380)
        let frame = PopoverAnchor(point: point, edge: .right, clearance: 30).frame(for: size)
        #expect(frame.maxX <= point.x - 30)
        #expect(abs(frame.midY - point.y) < 1)
    }
}

@MainActor
struct PopoverSizingTests {
    @Test func smallFolderGetsCompactGrid() throws {
        let store = FolderStore(fileURL: FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).json"))
        let folder = store.createFolder(name: "Browsers", items: ["Safari", "Notes", "Maps"].map {
            FolderItem(url: URL(fileURLWithPath: "/System/Applications/\($0).app"))
        })
        store.update(folder.id) { $0.grid = .fiveByFour }
        let model = PopoverViewModel(folderID: folder.id, store: store)
        #expect(model.columns == 3 && model.rows == 1)
        #expect(PopoverLayout.size(columns: 3, rows: 1).height < PopoverLayout.size(columns: 5, rows: 4).height)
    }

    @Test func largeFolderKeepsItsGridAndPages() throws {
        let store = FolderStore(fileURL: FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).json"))
        let items = (0..<14).map { FolderItem(url: URL(fileURLWithPath: "/tmp/item\($0)")) }
        let folder = store.createFolder(name: "Big", items: items)
        let model = PopoverViewModel(folderID: folder.id, store: store)
        #expect(model.columns == 3 && model.rows == 3)
        #expect(model.pages.count == 2)
    }
}

struct ProjectFolderTests {
    private func makeDirectory() throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("projects-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir.appendingPathComponent("zeta-app"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: dir.appendingPathComponent("Alpha"), withIntermediateDirectories: true)
        try Data().write(to: dir.appendingPathComponent("beta.md"))
        return dir
    }

    @Test func sortsByNameWithFoldersFirst() throws {
        let dir = try makeDirectory()
        let prefs = StackPreferences(sort: .name, foldersFirst: true)
        let names = StackLoader.folder(for: dir, prefs: prefs).items.map(\.name)
        #expect(names == ["Alpha", "zeta-app", "beta.md"])
        let mixed = StackLoader.folder(for: dir, prefs: StackPreferences(sort: .name)).items.map(\.name)
        #expect(mixed == ["Alpha", "beta.md", "zeta-app"])
    }

    @Test func stackCarriesGridAndTint() throws {
        let dir = try makeDirectory()
        let prefs = StackPreferences(grid: .threeByThree, tint: RGBAColor.presets[2])
        let folder = StackLoader.folder(for: dir, prefs: prefs)
        #expect(folder.grid == .threeByThree && folder.tint == RGBAColor.presets[2])
    }

    @MainActor @Test func settingsPersistPerDirectory() throws {
        let defaults = try #require(UserDefaults(suiteName: "com.pocketdock.tests.stacks.\(UUID().uuidString)"))
        let dir = try makeDirectory()
        let store = StackSettingsStore(defaults: defaults)
        #expect(store.prefs(for: dir).sort == .name) // project folders default to name order
        store.update(dir) { $0.sort = .dateModified; $0.display = .preview }
        let reloaded = StackSettingsStore(defaults: defaults).prefs(for: dir)
        #expect(reloaded.sort == .dateModified && reloaded.display == .preview)
    }

    @Test func pinsDirectoryOnce() {
        let pins = DockPinService(domain: "com.pocketdock.tests.addother.\(UUID().uuidString)")
        let dir = URL(fileURLWithPath: "/Users/test/Projects")
        pins.addOther(dir)
        pins.addOther(dir)
        #expect(pins.pinnedOthers().map(\.path) == ["/Users/test/Projects"])
    }
}

struct CrashSafeDockTests {
    private func makeHider(_ restarts: @escaping () -> Void) throws -> (SystemDockHider, String) {
        let domain = "com.pocketdock.tests.crash.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: "com.pocketdock.tests.crashsaved.\(UUID().uuidString)"))
        CFPreferencesSetAppValue("autohide" as CFString, false as CFPropertyList, domain as CFString)
        CFPreferencesAppSynchronize(domain as CFString)
        return (SystemDockHider(domain: domain, store: defaults, restartDock: restarts), domain)
    }

    private func autohide(_ domain: String) -> Bool? {
        CFPreferencesAppSynchronize(domain as CFString)
        return CFPreferencesCopyAppValue("autohide" as CFString, domain as CFString) as? Bool
    }

    @Test func watcherRestoresForTheProcessThatHidIt() throws {
        let (hider, domain) = try makeHider {}
        hider.hide(owner: 4242)
        hider.restore(ifOwnedBy: 4242)
        #expect(!hider.isHiding)
        #expect(autohide(domain) == false)
    }

    @Test func staleWatcherLeavesNewerOwnerAlone() throws {
        let (hider, domain) = try makeHider {}
        hider.hide(owner: 1111)
        hider.hide(owner: 2222) // relaunched PocketDock takes over; originals are kept
        hider.restore(ifOwnedBy: 1111)
        #expect(hider.isHiding)
        #expect(autohide(domain) == true)
        hider.restore(ifOwnedBy: 2222)
        #expect(autohide(domain) == false)
    }

    @Test func noOpAfterNormalQuitRestored() throws {
        var restarts = 0
        let (hider, _) = try makeHider { restarts += 1 }
        hider.hide(owner: 7)
        hider.restore()
        hider.restore(ifOwnedBy: 7)
        #expect(restarts == 2) // one hide, one restore; the watcher adds none
    }
}

@MainActor
struct SaveSafetyTests {
    private func tempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("save-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    @Test func failureIsReportedOnceAndRetryClearsIt() throws {
        let dir = try tempDir()
        let store = FolderStore(fileURL: dir.appendingPathComponent("folders.json"))
        var alerts = 0
        store.onSaveFailure = { _ in alerts += 1 }
        let folder = store.createFolder(name: "A")

        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: dir.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: dir.path) }
        store.update(folder.id) { $0.name = "B" }
        store.update(folder.id) { $0.name = "C" }
        #expect(store.saveError != nil)
        #expect(alerts == 1) // a failure streak alerts once, not on every change

        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: dir.path)
        store.retrySave()
        #expect(store.saveError == nil)
        #expect(FolderStore(fileURL: dir.appendingPathComponent("folders.json")).folders.first?.name == "C")
    }

    @Test func keepsBackupAndRestoresFromIt() throws {
        let dir = try tempDir()
        let file = dir.appendingPathComponent("folders.json")
        let store = FolderStore(fileURL: file)
        store.createFolder(name: "Kept")
        store.createFolder(name: "Latest") // the backup now holds the save before this one
        #expect(FileManager.default.fileExists(atPath: store.backupURL.path))

        try Data("{ broken".utf8).write(to: file)
        let reloaded = FolderStore(fileURL: file)
        #expect(reloaded.folders.map(\.name) == ["Kept"])
        #expect(reloaded.loadError?.contains("restored the backup") == true)
        // The restored folders are saved straight back, and the broken file is kept aside.
        #expect(FolderStore(fileURL: file).folders.map(\.name) == ["Kept"])
        #expect(try FileManager.default.contentsOfDirectory(atPath: dir.path).contains { $0.contains("unreadable") })
    }
}

@MainActor
struct UndoTests {
    private func makeStore() -> FolderStore {
        let store = FolderStore(fileURL: FileManager.default.temporaryDirectory.appendingPathComponent("undo-\(UUID().uuidString).json"))
        store.undoManager.groupsByEvent = false
        return store
    }

    /// Each change in its own group, as separate user actions would be.
    private func step(_ store: FolderStore, _ change: () -> Void) {
        store.undoManager.beginUndoGrouping()
        change()
        store.undoManager.endUndoGrouping()
    }

    private func items(_ names: [String]) -> [FolderItem] {
        names.map { FolderItem(url: URL(fileURLWithPath: "/tmp/\($0)")) }
    }

    @Test func removeItemUndoAndRedo() {
        let store = makeStore()
        var folder = DockFolder(name: "F")
        step(store) { folder = store.createFolder(name: "F", items: items(["a", "b"])) }
        let b = store.folder(folder.id)!.items[1]
        step(store) { store.removeItem(b.id, from: folder.id) }
        #expect(store.undoManager.undoActionName == "Remove Item")
        store.undoManager.undo()
        #expect(store.folder(folder.id)?.items.map(\.name) == ["a", "b"])
        store.undoManager.redo()
        #expect(store.folder(folder.id)?.items.map(\.name) == ["a"])
    }

    @Test func undoDeleteRestoresFolderAndNotifies() {
        let store = makeStore()
        var changed: [UUID] = []
        store.didChange = { changed.append($0.id) }
        var folder = DockFolder(name: "F")
        step(store) { folder = store.createFolder(name: "Keep", items: items(["a"])) }
        step(store) { store.delete(folder.id) }
        changed.removeAll()
        store.undoManager.undo()
        #expect(store.folder(folder.id)?.name == "Keep")
        #expect(changed == [folder.id]) // helper bundle gets rebuilt
    }

    @Test func renamesAreLeftToTheTextField() {
        let store = makeStore()
        var folder = DockFolder(name: "F")
        step(store) { folder = store.createFolder(name: "A") }
        store.undoManager.removeAllActions()
        store.update(folder.id) { $0.name = "AB" } // no grouping open: nothing should register
        #expect(!store.undoManager.canUndo)
    }

    @Test func wholeDragIsOneStep() {
        let store = makeStore()
        var folder = DockFolder(name: "F")
        step(store) { folder = store.createFolder(name: "F", items: items(["a", "b", "c"])) }
        store.undoManager.removeAllActions()
        let model = PopoverViewModel(folderID: folder.id, store: store)
        let ids = store.folder(folder.id)!.items.map(\.id)
        step(store) {
            model.dragStarted(store.folder(folder.id)!.items[0])
            model.dragMoved(ids[0], to: ids[1])
            model.dragMoved(ids[0], to: ids[2])
            model.dragEnded(store.folder(folder.id)!.items[2], outsidePopover: false)
        }
        #expect(store.folder(folder.id)?.items.map(\.name) == ["b", "c", "a"])
        store.undoManager.undo()
        #expect(store.folder(folder.id)?.items.map(\.name) == ["a", "b", "c"])
        #expect(!store.undoManager.canUndo)
    }
}

@MainActor
struct LauncherTests {
    @Test func catalogMergesFoldersAndStacksWithoutDuplicates() {
        var a = DockFolder(name: "A")
        a.items = ["x", "y"].map { FolderItem(url: URL(fileURLWithPath: "/tmp/\($0)")) }
        var stack = DockFolder(name: "Projects")
        stack.items = ["y", "z"].map { FolderItem(url: URL(fileURLWithPath: "/tmp/\($0)")) }
        let catalog = LauncherCatalog.folder(folders: [a], stacks: [stack])
        #expect(catalog.items.map(\.name) == ["x", "y", "z"])
        #expect(catalog.id == LauncherCatalog.id)
    }

    @Test func shortcutDefaultsToOptionSpaceAndPersists() throws {
        let defaults = try #require(UserDefaults(suiteName: "com.pocketdock.tests.launcher.\(UUID().uuidString)"))
        let settings = DockBarSettings(defaults: defaults)
        #expect(settings.launcherShortcut == .optionSpace)
        settings.setLauncherShortcut(.controlOptionSpace)
        #expect(DockBarSettings(defaults: defaults).launcherShortcut == .controlOptionSpace)
        #expect(LauncherShortcut.off.carbon == nil)
    }

    @Test func hotKeyRegistersAndUnregisters() {
        let service = HotKeyService()
        #expect(service.register(.shiftOptionSpace))
        #expect(service.register(.off))
        service.unregister()
    }

    @Test func centredAnchorSitsInUpperMiddle() throws {
        let screen = try #require(NSScreen.main)
        let size = CGSize(width: 476, height: 487)
        let frame = PopoverAnchor(point: NSPoint(x: screen.frame.midX, y: screen.frame.midY), edge: .center).frame(for: size)
        #expect(abs(frame.midX - screen.visibleFrame.midX) < 1)
        #expect(frame.maxY <= screen.visibleFrame.maxY)
    }
}

struct DockRearrangeTests {
    private func app(_ name: String, _ section: DockTile.Section = .main) -> DockElement {
        .tile(DockTile(id: name, kind: .app(URL(fileURLWithPath: "/Applications/\(name).app")), title: name,
                       running: false, section: section))
    }
    private let finder = DockElement.tile(DockTile(id: "finder", kind: .finder, title: "Finder", running: true))
    private let trash = DockElement.tile(DockTile(id: "trash", kind: .trash, title: "Trash", running: false, section: .others))
    private func stack(_ name: String) -> DockElement {
        .tile(DockTile(id: name, kind: .stack(URL(fileURLWithPath: "/tmp/\(name)")), title: name, running: false, section: .others))
    }

    @Test func movesWithinSectionAndNeverPastFixedTiles() {
        let elements = [finder, app("A"), app("B"), app("C"), .separator(1), stack("S1"), stack("S2"), trash]
        let geometry = DockBarGeometry(elements: elements, base: 48, large: 48)
        // Drag A onto C's slot.
        let moved = geometry.reordered(moving: "A", to: geometry.restCenters[3])
        #expect(moved.map(\.id) == ["finder", "B", "C", "A", "separator-1", "S1", "S2", "trash"])
        // Dragging C to the far left stops after Finder.
        #expect(geometry.reordered(moving: "C", to: -100).map(\.id).prefix(2) == ["finder", "C"])
        // Dragging A into the other section keeps it at the end of its own.
        #expect(geometry.reordered(moving: "A", to: geometry.restCenters[6]).map(\.id)[3] == "A")
        // Finder and Trash don't move.
        #expect(geometry.reordered(moving: "finder", to: geometry.restCenters[3]) == elements)
    }

    @Test func movableAndRemovableRules() {
        #expect(app("A").tile!.canMove && app("A").tile!.canRemove)
        #expect(!app("Open", .open).tile!.canMove && !app("Open", .open).tile!.canRemove)
        #expect(stack("S").tile!.canRemove)
        #expect(!finder.tile!.canMove && !trash.tile!.canRemove)
        let folder = DockTile(id: "f", kind: .folder(UUID()), title: "F", running: false)
        #expect(folder.canMove && !folder.canRemove)
    }

    @Test func reorderKeepsUnlistedEntriesAfter() {
        let pins = DockPinService(domain: "com.pocketdock.tests.reorder.\(UUID().uuidString)")
        let urls = ["A", "B", "C"].map { URL(fileURLWithPath: "/Applications/\($0).app") }
        urls.forEach { pins.add($0, label: $0.lastPathComponent, bundleID: "") }
        pins.reorderApps([urls[2], urls[0]])
        #expect(pins.pinnedApps().map(\.url.lastPathComponent) == ["C.app", "A.app", "B.app"])
    }
}

struct MultiDisplayTests {
    // Main 1512×982 at the origin, a 1920×1080 display to its right.
    private let frames = [NSRect(x: 0, y: 0, width: 1512, height: 982), NSRect(x: 1512, y: 0, width: 1920, height: 1080)]

    @Test func bottomEdgeOfEitherDisplayMovesTheDock() {
        #expect(DockBarController.displayIndex(withDockEdgeAt: NSPoint(x: 700, y: 1), frames: frames, position: .bottom) == 0)
        #expect(DockBarController.displayIndex(withDockEdgeAt: NSPoint(x: 2500, y: 1), frames: frames, position: .bottom) == 1)
        #expect(DockBarController.displayIndex(withDockEdgeAt: NSPoint(x: 700, y: 500), frames: frames, position: .bottom) == nil)
    }

    @Test func borderBetweenDisplaysIsNotADockEdge() {
        // Right dock: the shared border at x = 1512 must not count; the far right edge does.
        #expect(DockBarController.displayIndex(withDockEdgeAt: NSPoint(x: 1511, y: 500), frames: frames, position: .right) == nil)
        #expect(DockBarController.displayIndex(withDockEdgeAt: NSPoint(x: 3431, y: 500), frames: frames, position: .right) == 1)
        #expect(DockBarController.displayIndex(withDockEdgeAt: NSPoint(x: 0, y: 500), frames: frames, position: .left) == 0)
    }

    @Test func settingsFromBeforeTheDisplayOptionStillLoad() throws {
        let old = #"{"position":"right","iconSize":64,"magnify":false,"magnifiedSize":96,"autoHide":true,"showOpenApps":true}"#
        let prefs = try JSONDecoder().decode(DockBarPreferences.self, from: Data(old.utf8))
        #expect(prefs.position == .right && prefs.iconSize == 64 && prefs.autoHide)
        #expect(prefs.display == .followPointer)
    }
}

struct ProjectToolsTests {
    @Test func parsesBranchChangesAndAheadBehind() {
        let output = """
        # branch.oid 1a2b3c4d5e6f
        # branch.head feature/login
        # branch.upstream origin/feature/login
        # branch.ab +2 -1
        1 .M N... 100644 100644 100644 aaaa bbbb Sources/App.swift
        ? notes.txt
        """
        let status = GitStatus.parse(output)
        #expect(status == RepoStatus(branch: "feature/login", dirty: true, ahead: 2, behind: 1))
        #expect(status?.summary == "feature/login ↑2 ↓1")
    }

    @Test func cleanAndDetachedHeads() {
        #expect(GitStatus.parse("# branch.oid abc\n# branch.head main\n")?.dirty == false)
        #expect(GitStatus.parse("# branch.oid 9f8e7d6c5b4a\n# branch.head (detached)\n")?.branch == "9f8e7d6")
        #expect(GitStatus.parse("not git output") == nil)
    }

    @Test func readsARealRepository() async throws {
        try #require(GitStatus.isAvailable)
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("repo-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let git = Process()
        git.executableURL = URL(fileURLWithPath: "/usr/bin/git")
        git.arguments = ["-C", dir.path, "init", "-q", "-b", "trunk"]
        try git.run()
        git.waitUntilExit()
        try Data("hi".utf8).write(to: dir.appendingPathComponent("new.txt"))
        let plain = FileManager.default.temporaryDirectory.appendingPathComponent("plain-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: plain, withIntermediateDirectories: true)

        let statuses = await GitStatus.statuses(for: [dir, plain])
        #expect(statuses[dir.path] == RepoStatus(branch: "trunk", dirty: true, ahead: 0, behind: 0))
        #expect(statuses[plain.path] == nil)
    }

    @Test func oldFolderSettingsStillLoad() throws {
        let old = #"{"sort":"name","foldersFirst":true,"grid":"3x3","display":"preview"}"#
        let prefs = try JSONDecoder().decode(StackPreferences.self, from: Data(old.utf8))
        #expect(prefs.sort == .name && prefs.grid == .threeByThree && prefs.display == .preview)
        #expect(prefs.openFoldersWith == nil)
        #expect(DevApp.with(bundleID: "com.apple.Terminal")?.name == "Terminal")
    }
}

struct DockConversionTests {
    private func info(_ name: String, id: String, category: String = "") -> AppCatalog.AppInfo {
        AppCatalog.AppInfo(url: URL(fileURLWithPath: "/Applications/\(name).app"), name: name, bundleID: id, category: category)
    }

    @Test func groupsTwoOrMoreAndPlacesEachAppOnce() {
        let pinned = [
            info("Safari", id: "com.apple.Safari"),
            info("Chrome", id: "com.google.Chrome"),
            info("Code", id: "com.microsoft.VSCode", category: "public.app-category.developer-tools"),
            info("Terminal", id: "com.apple.Terminal", category: "public.app-category.utilities"),
            info("Notes", id: "com.apple.Notes", category: "public.app-category.productivity"),
        ]
        let browsers: Set<String> = ["com.apple.Safari", "com.google.Chrome"]
        let groups = DockConversion.plan(pinned: pinned, browserIDs: browsers)
        // Terminal is a known developer tool, so it joins Code rather than Utilities; Notes stays alone.
        #expect(groups.map(\.id) == ["browsers", "developer"])
        #expect(groups[1].apps.map(\.lastPathComponent) == ["Code.app", "Terminal.app"])
    }

    @Test func folderTakesTheFirstAppsSlot() {
        func entry(_ name: String) -> [String: Any] { ["path": "/Applications/\(name).app"] }
        let entries = [entry("Mail"), entry("Chrome"), entry("Music"), entry("Safari"), entry("Maps")]
        let folder: [String: Any] = ["path": "/Folders/Browsers.app"]
        let result = DockConversion.converted(entries,
                                              replacing: [([URL(fileURLWithPath: "/Applications/Safari.app"),
                                                            URL(fileURLWithPath: "/Applications/Chrome.app")], folder)],
                                              path: { $0["path"] as? String })
        #expect(result.compactMap { $0["path"] as? String } ==
                ["/Applications/Mail.app", "/Folders/Browsers.app", "/Applications/Music.app", "/Applications/Maps.app"])
    }

    @Test func backupWritesAnImportableFile() throws {
        let domain = "com.pocketdock.tests.backup.\(UUID().uuidString)"
        CFPreferencesSetAppValue("tilesize" as CFString, 48 as CFPropertyList, domain as CFString)
        CFPreferencesAppSynchronize(domain as CFString)
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("backups-\(UUID().uuidString)")
        let file = try DockPinService(domain: domain).backup(to: dir)
        let saved = try #require(NSDictionary(contentsOf: file))
        #expect(saved["tilesize"] as? Int == 48)
    }
}


@MainActor
struct FileWatcherTests {
    @Test func ignoresUnrelatedFilesNextToAWatchedFile() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("prefs-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let watched = dir.appendingPathComponent("com.apple.dock.plist")
        try Data("a".utf8).write(to: watched)
        try await Task.sleep(for: .milliseconds(500)) // let the creation event pass before watching
        var changes = 0
        let watcher = FileWatcher(delay: 0.05) { changes += 1 }
        watcher.watch(files: [watched])
        try Data("x".utf8).write(to: dir.appendingPathComponent("com.other.app.plist"))
        try await Task.sleep(for: .milliseconds(600))
        #expect(changes == 0)
        try Data("b".utf8).write(to: watched, options: .atomic)
        for _ in 0..<40 where changes == 0 { try await Task.sleep(for: .milliseconds(50)) }
        #expect(changes == 1)
        watcher.stop()
    }

    @Test func normalizesPrivatePrefixAsText() {
        #expect(FileWatcher.normalize("/private/var/folders/x/a.plist") == "/var/folders/x/a.plist")
        #expect(FileWatcher.normalize("/Users/me/Library/Preferences/com.apple.dock.plist") == "/Users/me/Library/Preferences/com.apple.dock.plist")
    }

    private func waitUntil(_ condition: () -> Bool) async {
        for _ in 0..<40 where !condition() { try? await Task.sleep(for: .milliseconds(50)) }
    }

    @Test func noticesNewFileInFolder() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("watch-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        var changes = 0
        let watcher = FileWatcher(delay: 0.05) { changes += 1 }
        watcher.watch(folders: [dir])
        try Data("x".utf8).write(to: dir.appendingPathComponent("download.zip"))
        await waitUntil { changes > 0 }
        #expect(changes == 1)
        watcher.stop()
    }

    @Test func keepsWatchingAFileReplacedByAtomicSave() async throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("prefs-\(UUID().uuidString).plist")
        try Data("a".utf8).write(to: file)
        var changes = 0
        let watcher = FileWatcher(delay: 0.05) { changes += 1 }
        watcher.watch(files: [file])
        try Data("b".utf8).write(to: file, options: .atomic) // replaces the file, like cfprefsd does
        await waitUntil { changes >= 1 }
        try await Task.sleep(for: .milliseconds(300))
        try Data("c".utf8).write(to: file, options: .atomic)
        await waitUntil { changes >= 2 }
        #expect(changes >= 2)
        #expect(watcher.watchedPaths.count == 1)
        watcher.stop()
    }
}

@MainActor
struct LinkIconTests {
    private func image(_ side: Int) -> NSImage {
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side, bitsPerSample: 8,
                                   samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                   bytesPerRow: 0, bitsPerPixel: 0)!
        let image = NSImage(size: NSSize(width: side, height: side))
        image.addRepresentation(rep)
        return image
    }

    private func waitFor(_ condition: () -> Bool) async {
        for _ in 0..<40 where !condition() { try? await Task.sleep(for: .milliseconds(25)) }
    }

    @Test func fetchesOnceCachesToDiskAndSignals() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("icons-\(UUID().uuidString)")
        var fetches = 0
        let store = LinkIconStore(directory: dir) { _ in fetches += 1; return self.image(180) }
        var loaded: [String] = []
        store.onLoaded = { loaded.append($0) }
        let link = try #require(FolderItem.link(from: "https://Example.com/page"))

        #expect(store.icon(for: link) == nil) // starts loading, draws the globe meanwhile
        await waitFor { store.icon(for: link) != nil }
        #expect(store.icon(for: link) != nil)
        #expect(fetches == 1 && loaded == ["example.com"])
        #expect(FileManager.default.fileExists(atPath: dir.appendingPathComponent("example.com.png").path))

        // A later launch reads the disk cache without asking the site again.
        let offline = LinkIconStore(directory: dir) { _ in Issue.record("should not fetch"); return nil }
        _ = offline.icon(for: link)
        await waitFor { offline.icon(for: link) != nil }
        #expect(offline.icon(for: link) != nil)
    }

    @Test func failureIsNotRetriedAndSignatureTracksLoadedIcons() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("icons-\(UUID().uuidString)")
        var fetches = 0
        let store = LinkIconStore(directory: dir) { url in
            fetches += 1
            return url.host() == "works.example" ? self.image(32) : nil
        }
        var folder = DockFolder(name: "Links")
        folder.items = ["works.example", "broken.example"].compactMap(FolderItem.link(from:))
        #expect(store.signature(for: folder) == "")
        folder.items.forEach { _ = store.icon(for: $0) }
        await waitFor { store.signature(for: folder) == "works.example" }
        #expect(store.signature(for: folder) == "works.example")
        folder.items.forEach { _ = store.icon(for: $0) }
        try await Task.sleep(for: .milliseconds(100))
        #expect(fetches == 2) // the broken site isn't asked again this launch
    }

    @Test func liveFetchFromARealSite() async throws {
        guard ProcessInfo.processInfo.environment["POCKETDOCK_LIVE_ICON"] == "1" else { return }
        let icon = await LinkIconStore.fetchIcon(URL(string: "https://github.com")!)
        let pixels = icon?.representations.map(\.pixelsWide).max() ?? 0
        print("LIVE github.com icon pixels:", pixels)
        #expect(pixels > 0)
    }
}


@MainActor
struct SmartFolderTests {
    private func app(_ name: String, _ id: String, _ category: String = "") -> AppCatalog.AppInfo {
        AppCatalog.AppInfo(url: URL(fileURLWithPath: "/Applications/\(name).app"), name: name, bundleID: id, category: category)
    }

    private var apps: [AppCatalog.AppInfo] {
        [app("Photoshop", "com.adobe.Photoshop"), app("Illustrator", "com.adobe.illustrator"),
         app("Rider", "com.jetbrains.rider", "public.app-category.developer-tools"),
         app("Safari", "com.apple.Safari"), app("Notes", "com.apple.Notes", "public.app-category.productivity")]
    }

    @Test func rulesSelectAndOrderApps() {
        let names = { (urls: [URL]) in urls.map { $0.deletingPathExtension().lastPathComponent } }
        #expect(names(SmartRule.evaluate(.nameContains("adobe"), apps: apps, browserIDs: [], lastUsed: { _ in nil }))
                == ["Illustrator", "Photoshop"])
        #expect(names(SmartRule.evaluate(.category(templateID: "developer"), apps: apps, browserIDs: [], lastUsed: { _ in nil }))
                == ["Rider"])
        #expect(SmartRule.evaluate(.nameContains("  "), apps: apps, browserIDs: [], lastUsed: { _ in nil }).isEmpty)
        let used: [String: Date] = ["Notes": Date(), "Safari": Date(timeIntervalSinceNow: -60), "Rider": Date(timeIntervalSinceNow: -3600)]
        let recent = SmartRule.evaluate(.recentlyUsed(count: 2), apps: apps, browserIDs: [],
                                        lastUsed: { used[$0.deletingPathExtension().lastPathComponent] })
        #expect(names(recent) == ["Notes", "Safari"])
    }

    @Test func refreshKeepsItemIdentity() {
        let existing = FolderItem(url: URL(fileURLWithPath: "/Applications/Notes.app"))
        let urls = [URL(fileURLWithPath: "/Applications/Safari.app"), URL(fileURLWithPath: "/Applications/Notes.app")]
        let items = SmartRule.items(for: urls, replacing: [existing])
        #expect(items.map(\.name) == ["Safari", "Notes"])
        #expect(items[1].id == existing.id)
    }

    @Test func foldersSavedBeforeSmartFoldersStillLoad() throws {
        let old = #"[{"id":"11111111-2222-3333-4444-555555555555","name":"Old","items":[],"grid":"3x3","icon":{"grid":{}}}]"#
        let folders = try JSONDecoder().decode([DockFolder].self, from: Data(old.utf8))
        #expect(folders.first?.name == "Old" && folders.first?.rule == nil)
        var smart = DockFolder(name: "S")
        smart.rule = .recentlyUsed(count: 8)
        let roundTrip = try JSONDecoder().decode(DockFolder.self, from: JSONEncoder().encode(smart))
        #expect(roundTrip.rule == .recentlyUsed(count: 8))
    }

    @Test func serviceFillsFolderFromInstalledAppsWithoutUndo() async throws {
        let store = FolderStore(fileURL: FileManager.default.temporaryDirectory.appendingPathComponent("smart-\(UUID().uuidString).json"))
        var folder = store.createFolder(name: "Notes Apps")
        store.update(folder.id) { $0.rule = .nameContains("Notes") }
        store.undoManager.removeAllActions()
        let service = SmartFolderService(store: store)
        service.refresh()
        for _ in 0..<100 where store.folder(folder.id)?.items.isEmpty != false { try await Task.sleep(for: .milliseconds(50)) }
        folder = try #require(store.folder(folder.id))
        #expect(folder.items.contains { $0.name == "Notes" })
        #expect(!store.undoManager.canUndo)
        // Read-only in the popover.
        #expect(PopoverViewModel(folderID: folder.id, store: store).isReadOnly)
    }
}

struct BackgroundLoadingTests {
    private func makeFolder() throws -> (dir: URL, file: URL) {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("pinned-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try Data().write(to: dir.appendingPathComponent("report.pdf"))
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("note-\(UUID().uuidString).txt")
        try Data().write(to: file)
        return (dir, file)
    }

    @Test func pinnedTilesAreClassifiedAndPreviewed() throws {
        let (dir, file) = try makeFolder()
        let missing = URL(fileURLWithPath: "/tmp/gone-\(UUID().uuidString)")
        let tiles = DockBarModel.otherTiles([(dir, StackPreferences(display: .preview)), (file, StackPreferences()), (missing, StackPreferences())])
        #expect(tiles.count == 2) // the missing one is dropped
        #expect(tiles[0].kind == .stack(dir) && tiles[0].preview?.items.map(\.name) == ["report.pdf"])
        #expect(tiles[1].kind == .file(file))
    }

    @Test func loadFoldersSkipsFilesAndRunsOffMain() async throws {
        let (dir, file) = try makeFolder()
        let folders = await StackLoader.loadFolders([(dir, StackPreferences()), (file, StackPreferences())])
        #expect(folders.count == 1 && folders[0].items.map(\.name) == ["report.pdf"])
        let loaded = await StackLoader.load(dir, prefs: StackPreferences())
        #expect(loaded.id == StackLoader.stableID(for: dir))
    }
}

struct OthersReloadTests {
    @Test func rereadFolderCountsAsUnchanged() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("again-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try Data().write(to: dir.appendingPathComponent("a.txt"))
        let entries = [(dir, StackPreferences(display: .preview))]
        let first = DockBarModel.otherTiles(entries), second = DockBarModel.otherTiles(entries)
        #expect(first != second) // item IDs differ on every read…
        #expect(DockBarModel.sameContent(first, second)) // …but nothing visible changed, so no reload loop
        try Data().write(to: dir.appendingPathComponent("b.txt"))
        #expect(!DockBarModel.sameContent(first, DockBarModel.otherTiles(entries)))
    }
}

@MainActor
struct DockUndoTests {
    private func makeModel() throws -> (DockBarModel, DockPinService, FolderStore) {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("dockundo-\(UUID().uuidString)")
        let pins = DockPinService(domain: "com.pocketdock.tests.dockundo.\(UUID().uuidString)")
        let store = FolderStore(fileURL: tmp.appendingPathComponent("folders.json"))
        store.undoManager.groupsByEvent = false
        let launcher = tmp.appendingPathComponent("launcher")
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        try Data("#!/bin/sh\n".utf8).write(to: launcher)
        let dock = DockHelperService(root: tmp.appendingPathComponent("Folders"), pins: pins, launcherSource: launcher,
                                     folderLookup: { store.folder($0) })
        let defaults = try #require(UserDefaults(suiteName: "com.pocketdock.tests.dockundo.defaults.\(UUID().uuidString)"))
        let model = DockBarModel(store: store, dock: dock, settings: DockBarSettings(defaults: defaults),
                                 stackSettings: StackSettingsStore(defaults: defaults), pins: pins)
        return (model, pins, store)
    }

    private func pinnedNames(_ pins: DockPinService) -> [String] {
        pins.pinnedApps().map { $0.url.deletingPathExtension().lastPathComponent }
    }

    private func app(_ name: String) -> DockTile {
        DockTile(id: "app-\(name)", kind: .app(URL(fileURLWithPath: "/Applications/\(name).app")), title: name, running: false)
    }

    private func step(_ store: FolderStore, _ change: () -> Void) {
        store.undoManager.beginUndoGrouping()
        change()
        store.undoManager.endUndoGrouping()
    }

    @Test func dragOffIsUndoableAndRedoable() throws {
        let (model, pins, store) = try makeModel()
        ["Mail", "Music"].forEach { pins.add(URL(fileURLWithPath: "/Applications/\($0).app"), label: $0, bundleID: "") }
        step(store) { model.remove(app("Mail")) }
        #expect(pinnedNames(pins) == ["Music"])
        #expect(store.undoManager.undoActionName == "Remove from Dock")
        store.undoManager.undo()
        #expect(pinnedNames(pins) == ["Mail", "Music"])
        store.undoManager.redo()
        #expect(pinnedNames(pins) == ["Music"])
    }

    @Test func rearrangingIsOneUndoStep() throws {
        let (model, pins, store) = try makeModel()
        ["A", "B", "C"].forEach { pins.add(URL(fileURLWithPath: "/Applications/\($0).app"), label: $0, bundleID: "") }
        step(store) { model.commitOrder([app("C"), app("A"), app("B")]) }
        #expect(pinnedNames(pins) == ["C", "A", "B"])
        store.undoManager.undo()
        #expect(pinnedNames(pins) == ["A", "B", "C"])
        #expect(!store.undoManager.canUndo)
    }

    @Test func noChangeRecordsNothing() throws {
        let (model, pins, store) = try makeModel()
        pins.add(URL(fileURLWithPath: "/Applications/A.app"), label: "A", bundleID: "")
        model.remove(app("Finder")) // not pinned: nothing changes
        #expect(!store.undoManager.canUndo)
        #expect(pins.snapshot() == pins.snapshot())
    }
}

struct LauncherAllAppsTests {
    @Test func appsFollowFoldersWithoutDuplicates() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("apps-\(UUID().uuidString)")
        let real = dir.appendingPathComponent("Real/Editor.app")
        try FileManager.default.createDirectory(at: real, withIntermediateDirectories: true)
        let link = dir.appendingPathComponent("Editor.app")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: real)
        let other = dir.appendingPathComponent("Other.app")
        try FileManager.default.createDirectory(at: other, withIntermediateDirectories: true)

        var folder = DockFolder(name: "Dev")
        folder.items = [FolderItem(url: link)] // pinned through the link
        let catalog = LauncherCatalog.folder(folders: [folder], stacks: [], apps: [real, other])
        #expect(catalog.items.map(\.location) == [link.path, other.path]) // linked app counted once, folder copy kept
    }

    @Test func installedAppsAreSearchable() {
        let apps = AppCatalog.installedApps().map(\.url)
        let catalog = LauncherCatalog.folder(folders: [], stacks: [], apps: apps)
        #expect(catalog.items.contains { $0.name == "Notes" })
        #expect(catalog.items.allSatisfy { $0.kind == .app })
    }
}

@MainActor
struct FolderShortcutTests {
    @Test func labelsAndKeyCodes() {
        #expect(FolderShortcuts.controlOption.label(for: 0) == "⌃⌥1")
        #expect(FolderShortcuts.option.label(for: 8) == "⌥9")
        #expect(FolderShortcuts.controlOption.label(for: 9) == nil) // only the first nine folders
        #expect(FolderShortcuts.off.label(for: 0) == nil && FolderShortcuts.off.modifiers == nil)
        #expect(FolderShortcuts.digitKeyCodes.count == 9 && Set(FolderShortcuts.digitKeyCodes).count == 9)
    }

    @Test func defaultsToControlOptionAndPersists() throws {
        let defaults = try #require(UserDefaults(suiteName: "com.pocketdock.tests.foldershortcuts.\(UUID().uuidString)"))
        let settings = DockBarSettings(defaults: defaults)
        #expect(settings.folderShortcuts == .controlOption)
        settings.setFolderShortcuts(.off)
        #expect(DockBarSettings(defaults: defaults).folderShortcuts == .off)
    }

    @Test func registersNineAndClearsThem() {
        let service = HotKeyService()
        #expect(service.register(.controlOption) { _ in } == 9)
        #expect(service.register(.off) { _ in } == 0)
        #expect(service.register(.shiftOptionSpace)) // the launcher shortcut is independent
        service.unregister()
    }
}

@MainActor
struct DropToPinTests {
    private func makeModel() throws -> (DockBarModel, DockPinService, FolderStore) {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("droppin-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        let pins = DockPinService(domain: "com.pocketdock.tests.droppin.\(UUID().uuidString)")
        let store = FolderStore(fileURL: tmp.appendingPathComponent("folders.json"))
        store.undoManager.groupsByEvent = false
        let launcher = tmp.appendingPathComponent("launcher")
        try Data("#!/bin/sh\n".utf8).write(to: launcher)
        let dock = DockHelperService(root: tmp.appendingPathComponent("Folders"), pins: pins, launcherSource: launcher,
                                     folderLookup: { store.folder($0) })
        let defaults = try #require(UserDefaults(suiteName: "com.pocketdock.tests.droppin.d.\(UUID().uuidString)"))
        let model = DockBarModel(store: store, dock: dock, settings: DockBarSettings(defaults: defaults),
                                 stackSettings: StackSettingsStore(defaults: defaults), pins: pins)
        return (model, pins, store)
    }

    private func appURL(_ name: String) -> URL { URL(fileURLWithPath: "/Applications/\(name).app") }
    private func app(_ name: String, _ section: DockTile.Section = .main) -> DockTile {
        DockTile(id: "app-\(appURL(name).path)", kind: .app(appURL(name)), title: name, running: false, section: section)
    }

    @Test func dropActionsMatchTheMacOSDock() throws {
        let (model, _, _) = try makeModel()
        let doc = URL(fileURLWithPath: "/tmp/report.pdf")
        let folder = FileManager.default.temporaryDirectory
        let folderTile = DockTile(id: "f", kind: .folder(UUID()), title: "F", running: false)
        #expect(model.dropAction(for: [doc], on: app("Preview")) == .openWith(appURL("Preview")))
        #expect(model.dropAction(for: [appURL("Zed")], on: app("Preview")) == .pin(.main)) // apps never "open with"
        #expect(model.dropAction(for: [appURL("Zed")], on: nil) == .pin(.main))
        #expect(model.dropAction(for: [folder], on: nil) == .pin(.others))
        #expect(model.dropAction(for: [doc], on: nil) == .none)
        if case .addToFolder = model.dropAction(for: [appURL("Zed")], on: folderTile) {} else { Issue.record("folder tile should take the drop") }
        #expect(model.dropAction(for: [doc], on: DockTile(id: "trash", kind: .trash, title: "Trash", running: false, section: .others)) == .trash)
    }

    @Test func insertsAtThePointerAndMovesExistingTiles() {
        let finder = DockElement.tile(DockTile(id: "finder", kind: .finder, title: "Finder", running: true))
        let elements: [DockElement] = [finder, .tile(app("A")), .tile(app("B")), .separator(1), .tile(app("Open", .open))]
        let geometry = DockBarGeometry(elements: elements, base: 48, large: 48)
        // Between A and B.
        let between = (geometry.restCenters[1] + geometry.restCenters[2]) / 2
        #expect(geometry.inserting([app("New")], at: between).map(\.id) == ["finder", app("A").id, app("New").id, app("B").id, "separator-1", app("Open").id])
        // Far left still stays after Finder.
        #expect(geometry.inserting([app("New")], at: -100).map(\.id).prefix(2) == ["finder", app("New").id])
        // Pinning an open app moves it out of the open section instead of duplicating it.
        let moved = geometry.inserting([app("Open")], at: between).map(\.id)
        #expect(moved.filter { $0 == app("Open").id }.count == 1 && moved[2] == app("Open").id)
    }

    @Test func pinAtSpotIsOneUndoStep() throws {
        let (model, pins, store) = try makeModel()
        ["A", "B"].forEach { pins.add(appURL($0), label: $0, bundleID: "") }
        let finder = DockElement.tile(DockTile(id: "finder", kind: .finder, title: "Finder", running: true))
        let order: [DockElement] = [finder, .tile(app("A")), .tile(app("New")), .tile(app("B"))]
        store.undoManager.beginUndoGrouping()
        model.pin([appURL("New")], section: .main, order: order)
        store.undoManager.endUndoGrouping()
        #expect(pins.pinnedApps().map { $0.url.deletingPathExtension().lastPathComponent } == ["A", "New", "B"])
        store.undoManager.undo()
        #expect(pins.pinnedApps().map { $0.url.deletingPathExtension().lastPathComponent } == ["A", "B"])
    }
}

@MainActor
struct DockKeyboardTests {
    private func tile(_ title: String) -> DockElement {
        .tile(DockTile(id: title, kind: .trash, title: title, running: false))
    }
    private var elements: [DockElement] {
        [tile("Finder"), tile("Safari"), .separator(1), tile("Slack"), tile("Trash")]
    }

    @Test func movesSkippingSeparatorsAndStopsAtEnds() {
        #expect(DockKeyboard.move(from: nil, by: 1, in: elements) == 0)  // starts at the first tile
        #expect(DockKeyboard.move(from: nil, by: -1, in: elements) == 4) // or the last, going back
        #expect(DockKeyboard.move(from: 1, by: 1, in: elements) == 3)    // skips the divider
        #expect(DockKeyboard.move(from: 3, by: -1, in: elements) == 1)
        #expect(DockKeyboard.move(from: 4, by: 1, in: elements) == 4)    // stays at the end
        #expect(DockKeyboard.move(from: 0, by: -1, in: elements) == 0)
        #expect(DockKeyboard.move(from: nil, by: 1, in: [.separator(1)]) == nil)
    }

    @Test func letterJumpsToNextMatchAndWraps() {
        #expect(DockKeyboard.jump(to: "s", after: 0, in: elements) == 1)  // Safari
        #expect(DockKeyboard.jump(to: "S", after: 1, in: elements) == 3)  // then Slack
        #expect(DockKeyboard.jump(to: "s", after: 3, in: elements) == 1)  // wraps to Safari
        #expect(DockKeyboard.jump(to: "x", after: 0, in: elements) == nil)
    }

    @Test func panelTakesFocusOnlyInKeyboardMode() {
        let panel = DockPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        #expect(!panel.canBecomeKey)
        panel.acceptsKeyFocus = true
        #expect(panel.canBecomeKey)
    }

    @Test func dockFocusShortcutRegisters() {
        let service = HotKeyService()
        #expect(service.registerDockFocus(true) {})
        #expect(service.registerDockFocus(false) {})
    }
}
