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

## Continuous integration and releases

GitHub Actions (`.github/workflows/`):

- **Tests** run `scripts/test.sh` and build the app on every push to `main` and every pull request.
- **Release** publishes a GitHub Release when you push a version tag:

  ```bash
  git tag v1.0.0 && git push origin v1.0.0
  ```

  It tests, builds with that version, zips the app with a SHA-256 checksum, and attaches both to the
  release. Pull requests that change the release pipeline get a dry run with nothing published.

  The tag is checked first: it must be on `main`, on a commit not already released, and newer than
  the last release. A refused tag is deleted and nothing is published. Check one before pushing it
  with `scripts/check-release-tag.sh v1.2.0 main`.
- **`main` is protected**: pull requests need the **test** check to pass before merging, and direct
  pushes, force-pushes and deleting `main` are blocked, for admins too.
- **Dependabot** checks monthly for updates to the actions the workflows use.

Releases are unsigned (ad hoc) until you add Developer ID secrets to the repository; the release
workflow then signs and notarizes automatically. The secrets are listed at the top of
`.github/workflows/release.yml`. To sign and notarize locally instead, use `scripts/release.sh`
(instructions inside). Unsigned downloads need right-click › Open the first time.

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
