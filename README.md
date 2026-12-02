# PocketDock

Folders of apps, files and links that live in the macOS Dock. Click a folder's Dock icon and a glass popover opens above it.

Requires macOS 14 or later.

## Build and run

```bash
scripts/install.sh            # builds, moves the app to /Applications and opens it
scripts/build-app.sh          # builds build/PocketDock.app only (ad-hoc signed)
scripts/test.sh               # runs the test suite
```

Installing to `/Applications` lets Spotlight (⌘Space) find PocketDock and lets Launch at Login work. Opening it from Spotlight, Finder or Launchpad shows the folder editor; Dock-folder clicks and login launches stay in the menu bar.

## Releasing to other Macs

Builds are signed ad hoc with the hardened runtime, which is enough on this Mac. To give PocketDock to
someone else without Gatekeeper warnings, it needs a Developer ID certificate (Apple Developer Program)
and notarization:

```bash
xcrun notarytool store-credentials pocketdock-notary   # once; prompts for your Apple credentials
DEVELOPER_ID="Developer ID Application: Your Name (TEAMID)" NOTARY_PROFILE=pocketdock-notary scripts/release.sh
```

`scripts/release.sh` signs, submits to Apple, staples the ticket and writes `build/PocketDock-<version>.zip`.
There is no auto-update; install new versions by hand.

## How a Dock folder works

1. Each folder gets a small bundle at `~/Library/Application Support/PocketDock/Folders/<id>/<Name>.app`.
   It contains `FolderLauncher` (copied from PocketDock.app), an `Info.plist` holding the folder ID, and a generated `FolderIcon.icns`.
2. **Add to Dock** writes the bundle into the Dock's `persistent-apps` list and relaunches the Dock.
3. Clicking the tile runs `FolderLauncher`, which opens `pocketdock://open/<id>` and exits.
4. PocketDock reads the pointer position (still over the tile) and the Dock's orientation, then springs the popover open from that edge.

Icon changes show in the Dock right away: PocketDock also applies each folder icon as the bundle's Finder custom icon, which makes the Dock redraw the tile. A renamed folder's Dock label only changes after the Dock relaunches, so the editor then shows **Update Dock Name**.

## Popover keys

| Key | Action |
|---|---|
| Type | Filter items |
| Arrows | Move selection |
| Return | Open selected item (the top match while filtering) |
| Space | Quick Look the selected file |
| Esc | Clear filter, then close |
| ⌘, | Edit folder |

Drag items to reorder them. Drag an item outside the popover to remove it. Drop apps, files or links from Finder or a browser onto the popover or editor to add them.

## Layout

```
Sources/PocketDock/
  App/          main.swift, AppDelegate (URL scheme, editor window, main menu)
  Models/       DockFolder, FolderItem, GridSize, FolderIcon, RGBAColor, AppPaths
  ViewModels/   FolderStore (persistence), FoldersViewModel (user intents), PopoverViewModel
  Services/     DockHelperService (bundle generation), DockPinService (Dock plist),
                IconCompositor (ImageRenderer → .icns), AppCatalog (templates), StatusMenuController
  Views/        Popover (panel, grid, drag source), Editor, Shared (FolderIconView)
Sources/FolderLauncher/   the executable inside every folder bundle
```

Folders are saved to `~/Library/Application Support/PocketDock/folders.json`. If that file can't be read, it is renamed rather than overwritten, and the editor shows where it went.
