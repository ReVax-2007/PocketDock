# PocketDock

PocketDock puts iPhone-style folders in your Mac's Dock. Group apps, files, folders and web links
into folders; each folder sits in the Dock as a single icon showing a preview of what's inside, and
clicking it opens a glass popover with everything in it.

It can also replace the macOS Dock with its own: the same layout, plus folders, real-folder stacks
with git status for your projects, magnification, auto-hide, drag-and-drop, undo, and full keyboard
and VoiceOver control. A global launcher (⌥Space) searches every folder and every installed app.

PocketDock is a menu bar app for macOS 14 Sonoma and later, written in Swift and SwiftUI.

---

## Contents

- [What it does](#what-it-does)
- [Requirements](#requirements)
- [Installing](#installing)
  - [Homebrew](#option-1-homebrew)
  - [Opening it the first time](#opening-it-the-first-time)
- [First run](#first-run)
- [The ideas behind it](#the-ideas-behind-it)
- [Using PocketDock](#using-pocketdock)
  - [Creating folders](#creating-folders)
  - [Editing a folder](#editing-a-folder)
  - [Putting a folder in the Dock](#putting-a-folder-in-the-dock)
  - [Opening a folder: the popover](#opening-a-folder-the-popover)
  - [The launcher (⌥Space)](#the-launcher-space)
  - [Folder shortcuts (⌃⌥1–9)](#folder-shortcuts-19)
  - [Smart folders](#smart-folders)
  - [Converting your current Dock](#converting-your-current-dock)
  - [Replacing the macOS Dock](#replacing-the-macos-dock)
  - [Real folders in the dock (stacks)](#real-folders-in-the-dock-stacks)
  - [Project folders and git](#project-folders-and-git)
  - [Undo](#undo)
  - [The menu bar menu](#the-menu-bar-menu)
  - [Backing up and moving your folders](#backing-up-and-moving-your-folders)
  - [Launch at Login](#launch-at-login)
- [Keyboard shortcuts](#keyboard-shortcuts)
- [Settings reference](#settings-reference)
- [Where your data lives](#where-your-data-lives)
- [Privacy and permissions](#privacy-and-permissions)
- [Troubleshooting](#troubleshooting)
- [Uninstalling](#uninstalling)
- [Limitations](#limitations)
- [Development](#development)
  - [Building from source](#building-from-source)
  - [Scripts](#scripts)
  - [Tests](#tests)
  - [Project layout](#project-layout)
  - [How it works](#how-it-works)
  - [Continuous integration](#continuous-integration)
  - [Making a release](#making-a-release)
  - [Signing and notarization](#signing-and-notarization)
  - [Contributing changes](#contributing-changes)
  - [Updating the Homebrew cask](#updating-the-homebrew-cask)
- [License](#license)

---

## What it does

**Folders in the Dock**
- Group apps, documents, folders and web links into folders.
- Each folder appears in the macOS Dock as its own icon: a 2×2 or 3×3 preview of its first items on
  a frosted, optionally tinted tile, or an SF Symbol, emoji or image of your choice.
- Clicking the icon opens a popover above it, with the folder's contents in a grid.
- A dot appears under a folder's icon when any app inside it is running, and under each running app
  in the popover.

**The popover**
- Type to filter, use the arrow keys, Return to open, Space for Quick Look.
- Drag items to reorder them, drag one out to remove it, drop files, apps or links in to add them.
- Links show the website's real icon.
- Sized to its contents, with pages for large folders.

**Finding things**
- **Launcher (⌥Space):** a Spotlight-style search over every folder, every pinned folder and every
  installed app.
- **Folder shortcuts (⌃⌥1–⌃⌥9):** open your first nine folders from anywhere.

**Organizing**
- **Templates:** fill a folder from installed apps by category (Browsers, Developer Tools, Adobe Suite…).
- **Smart folders:** keep themselves up to date: all apps in a category, apps whose name contains
  some text, or your most recently used apps.
- **Convert My Dock:** groups the apps already in your Dock into suggested folders in one step.

**PocketDock's own dock (optional)**
- Replaces and hides the macOS Dock, showing the same layout: Finder, your pinned apps and folders,
  open apps, pinned folders and files, and the Trash.
- Apps that live in a PocketDock folder don't get their own tile; their folder shows the running dot.
- Magnification, auto-hide, left/bottom/right position, and following the pointer between displays.
- Real folders (Downloads, OneDrive, project directories) open as stacks with their own settings.
- Drag tiles to rearrange, drag them off to remove, drop apps or folders on it to pin them.
- Full keyboard control (⌃⌥D) and VoiceOver support.
- If PocketDock quits or crashes, your macOS Dock comes back automatically.

**Safety nets**
- Undo for folder edits and dock changes (⌘Z, or Undo in the menus).
- An automatic backup of your folders before every save, and a warning if a save fails.
- A full backup of your Dock settings before PocketDock converts or rearranges it.

---

## Requirements

- **macOS 14 Sonoma or later.**
- **Apple silicon** for Homebrew and the downloadable releases. On an Intel Mac, build it from
  source.
- **To use it:** nothing else. PocketDock needs no special permissions (no Accessibility or Screen
  Recording access).
- **To build it from source:** a Swift 6 toolchain, from Xcode 16 or later or the Xcode Command Line
  Tools (`xcode-select --install`).
- **For git status on project folders (optional):** git, which comes with Xcode or the Command Line Tools.

---

## Installing

### Option 1: Homebrew

```bash
brew tap ReVax-2007/pocketdock
brew install --cask pocketdock
```

The first time you tap it, Homebrew 7 asks you to trust the tap:

```bash
brew trust revax-2007/pocketdock
```

Homebrew checks the download against the checksum in the cask and installs **PocketDock.app** in
`/Applications`. Then [open it the first time](#opening-it-the-first-time).

To update later:

```bash
brew upgrade --cask pocketdock
```

The tap lives at [ReVax-2007/homebrew-pocketdock](https://github.com/ReVax-2007/homebrew-pocketdock).

### Option 2: download a release

1. Open the [Releases](https://github.com/ReVax-2007/PocketDock/releases) page and download
   `PocketDock-<version>.zip`.
2. Optionally, check the download against the `.sha256` file next to it:
   ```bash
   shasum -a 256 -c PocketDock-1.1.0.zip.sha256
   ```
3. Unzip it and move **PocketDock.app** to your **Applications** folder.
4. [Open it the first time](#opening-it-the-first-time).

### Option 3: build and install from source

```bash
git clone https://github.com/ReVax-2007/PocketDock.git
cd PocketDock
scripts/install.sh
```

`scripts/install.sh` builds the app, quits any running copy, moves the new one to
`/Applications/PocketDock.app`, registers it with macOS and opens it. Run it again whenever you want
to install the latest code.

> **Install to `/Applications`.** Spotlight ranks apps there first (so ⌘Space finds PocketDock), and
> Launch at Login only works for apps in `/Applications`.

A copy you build yourself opens straight away; the steps below are only for downloaded copies.

### Opening it the first time

Releases aren't signed with an Apple Developer ID or notarized by Apple, so macOS blocks the first
launch of a downloaded copy, whether it came from Homebrew or the zip. You only do this once:

- **macOS 15 Sequoia and later:** open PocketDock. When macOS says it can't verify it, click
  **Done**. Then open **System Settings › Privacy & Security**, scroll down to **Security**, click
  **Open Anyway** next to PocketDock and confirm.
- **macOS 14 Sonoma:** right-click **PocketDock.app** › **Open**, then click **Open**.

Or remove the download's quarantine flag from Terminal, which skips the prompt. Only do this for
software you trust, since it turns off that check for this app:

```bash
xattr -dr com.apple.quarantine /Applications/PocketDock.app
```

Homebrew's old `--no-quarantine` option no longer exists, so use one of the ways above.

---

## First run

When PocketDock opens for the first time:

- A **grid icon** appears in the menu bar. This is PocketDock's home: every feature is reachable
  from its menu.
- The **folder editor** opens with three ways to start:
  - **Convert My Dock…**: turn the apps already in your Dock into folders ([details](#converting-your-current-dock)).
  - **New Empty Folder**: then drag apps, files or links into it.
  - **From Installed Apps**: a folder filled from a category, such as all your browsers.

PocketDock has no Dock icon of its own while it runs in the background. It shows one only while the
editor or a settings window is open, so those windows can be found with ⌘Tab.

Opening PocketDock again (from Spotlight, Finder or Launchpad) brings the editor back. Clicks on Dock
folders and launches at login stay quietly in the menu bar.

---

## The ideas behind it

A few terms used throughout this guide:

| Term | What it is |
|---|---|
| **Folder** | A PocketDock group of apps, files, folders and links that you put together. Stored by PocketDock. |
| **Dock folder** | A folder shown in the macOS Dock. PocketDock creates a tiny app for each one, which is what the Dock displays. |
| **Popover** | The glass panel that opens when you click a folder, showing its contents. |
| **Smart folder** | A folder whose contents follow a rule (a category, a name, recent use) and update themselves. |
| **Stack** | A real folder on disk, such as Downloads or a project directory, pinned in the dock and opened in a popover. |
| **PocketDock's dock** | PocketDock's optional replacement for the macOS Dock. |
| **Launcher** | The ⌥Space search over everything. |

---

## Using PocketDock

### Creating folders

There are several ways, all in the editor's **+** toolbar button (click for an empty folder, or
click and hold for the options) and in the menu bar menu:

- **Empty Folder:** start blank, then add items.
- **From Installed Apps ›** a category: a folder filled with matching apps found in `/Applications`,
  `/System/Applications`, their `Utilities` folders and `~/Applications`. Categories:
  Browsers, Adobe Suite, Developer Tools, Utilities, Productivity, Design & Photo, Music & Video,
  Communication, Games.
- **Smart Folder (updates itself) ›** a rule ([details](#smart-folders)).
- **Convert My Dock…** ([details](#converting-your-current-dock)).

New folders are named for you ("New Folder", "New Folder 2"…). Rename them in the editor.

### Editing a folder

Open the editor with **Edit Folders…** in the menu bar menu (⌘,), the **≡** button in a folder's
popover, or by opening PocketDock from Spotlight. Pick a folder in the sidebar. The sidebar marks
smart folders with ✨, folders in the Dock with a Dock symbol, and shows each folder's shortcut
(⌃⌥1…).

**Header**
- Click the name to rename the folder.
- **Add to Dock** / **Remove from Dock**, and **Show in Finder** (reveals the folder's Dock app).
- **Update Dock Name** appears after renaming a folder that's in the Dock ([why](#putting-a-folder-in-the-dock)).

**Appearance**
- **Icon:** the Dock icon's style.
  - **App Grid:** a 2×2 preview of up to four items, or a 3×3 preview of the first nine.
  - **Symbol:** any SF Symbol, by name (for example `star.fill`).
  - **Emoji:** one emoji; **Emoji & Symbols** opens the character picker.
  - **Image:** any image file. PocketDock keeps its own copy, so moving the original is fine.
- **Tint:** none (frosted light gray), one of the preset colors, or any color from the color picker.
  The tint colors both the Dock icon and the popover.
- **Grid:** the popover's largest grid: 3 × 3, 4 × 3, 4 × 4 or 5 × 4. Popovers shrink to fit smaller
  folders; bigger folders get pages.

**Items**
- **Add Apps or Files…** opens a file picker (it starts in Applications; folders work too).
- **Quick Add ›** a category adds matching installed apps that aren't already in the folder.
- Type a web address (`example.com` or a full `https://` link) and click **Add Link**.
- Drag apps, files, folders or links from Finder or a browser anywhere onto the editor.
- Drag rows to reorder them; remove one with its **–** button or right-click › **Remove from Folder**.
- Items that no longer exist where they were saved show a warning triangle.

**Delete Folder…** removes the folder after asking. Nothing inside it is touched: only the folder goes.

Changes save automatically.

### Putting a folder in the Dock

Click **Add to Dock** in the editor (or **Add to Dock** in the folder's submenu in the menu bar menu).
PocketDock adds the folder to the end of your Dock's apps and relaunches the Dock, which takes a second.

- The icon updates by itself when you change the folder's items, icon or tint.
- A dot appears under it when an app inside the folder is running.
- **Renaming:** the Dock only reads names when it starts, so after renaming a folder that's in the
  Dock, click **Update Dock Name** in the editor (or **Update Dock Names** in the menu bar menu). The
  Dock relaunches with the new name.
- **Removing:** **Remove from Dock** in the editor, or drag it out of the Dock like any other icon.

### Opening a folder: the popover

Click a folder in the Dock and its popover springs open from the icon. It works with the Dock at the
bottom, left or right, and with auto-hide on.

**Header:** the folder's name, a **Filter** field (already active, so just type), and **≡** to edit
the folder. Stacks also have a folder button that opens the real folder in Finder.

**Opening things**
- Click an item to open it: apps launch, documents open in their app, links open in your browser,
  folders open in Finder (or in your editor, for [project folders](#project-folders-and-git)).
- Right-click for **Open**, **Open In ▸** (for folders), **Quick Look**, **Show in Finder** and
  **Remove from Folder**.
- Running apps have a dot under their name.

**Keyboard**

| Key | Action |
|---|---|
| Type | Filter by name (or path) |
| ← → ↑ ↓ | Move the selection (the first press shows it) |
| Return | Open the selected item; while filtering, the top match |
| Space | Quick Look the selected file |
| Esc | Clear the filter; press again to close |
| ⌘, | Edit this folder (stacks: folder settings) |
| ⌘W | Close |
| ⌘Z / ⇧⌘Z | Undo / redo |

**Drag and drop**
- Drag an item onto another to reorder. The whole drag is one undo step.
- Drag an item out of the popover and let go to remove it from the folder. An **Undo** bar appears
  at the bottom for a few seconds.
- Drop apps, files, folders or links from Finder or a browser onto the popover to add them.
- In stacks, dragging an item out drags the real file (into Mail, Slack, Finder…) instead.

**Closing:** click anywhere else, press Esc, or click the folder's Dock icon again.

### The launcher (⌥Space)

Press **⌥Space** anywhere for a Spotlight-style search, in the middle of the screen you're using.

It lists, in this order and each only once:
1. Items in your PocketDock folders.
2. Contents of folders pinned in the dock (Downloads, project directories…).
3. Every other installed app, alphabetically.

Type to filter, press Return to open the top match, or use the arrow keys. It opens instantly with
your folders' items and fills in the rest a moment later. Press ⌥Space or Esc to close it.

Change the shortcut (⌥Space, ⌃⌥Space, ⇧⌥Space or Off) in **Dock Settings › Launcher shortcut**. It's
also in the menu bar menu as **Search Folders**. ⌘Space and ⌃Space aren't offered because macOS uses
them for Spotlight and for switching keyboard languages.

### Folder shortcuts (⌃⌥1–9)

**⌃⌥1** to **⌃⌥9** open your first nine folders, in the editor sidebar's order, in the middle of the
screen. Press the same shortcut again to close it. Each folder's shortcut is shown in the sidebar.

Change them in **Dock Settings › Folder shortcuts**: Off, ⌃⌥ 1–9 (default), or ⌥ 1–9. Plain ⌥+digit
isn't the default because it would take over characters typed with Option (⌥2 is ™ on a US keyboard).

### Smart folders

A smart folder fills and updates itself from a rule. Create one from the **+** menu's
**Smart Folder (updates itself)** section:

| Rule | Contains | Updates |
|---|---|---|
| **Category** | All installed apps in a category, such as All Developer Tools | When apps are installed or removed |
| **Name Contains** | Apps whose name or bundle ID contains your text (e.g. `Adobe`, `JetBrains`) | When apps are installed or removed |
| **Recently Used** | Your 4–40 most recently opened apps, newest first (12 by default) | Also as you open apps |

- In the editor, the **Smart Folder** section lets you change the rule type and its setting.
- The rule decides what's inside, so items can't be added, removed or reordered by hand, in the
  editor or the popover.
- **Convert to Regular Folder** keeps the current contents and hands control back to you.
- Automatic updates never appear in your undo history.

### Converting your current Dock

**Convert My Dock…** (menu bar menu, or the editor's first-run screen) looks at the apps pinned in your
Dock, groups them by category, and suggests a folder for every group of two or more.

1. Review the suggested folders. Untick any you don't want, and rename them if you like.
2. Click **Create N Folders**.

PocketDock then:
- saves a full backup of your Dock settings to
  `~/Library/Application Support/PocketDock/Dock Backups/`;
- creates the folders;
- puts each folder in the Dock where its first app was, and removes the apps it absorbed. Apps that
  didn't fit a group stay where they are.

The last screen shows the exact Terminal command that puts your Dock back from the backup.

### Replacing the macOS Dock

PocketDock can hide the macOS Dock and show its own. Turn it on with **Use PocketDock as Dock** in the
menu bar menu or Dock Settings, and confirm.

**What it shows**, in the macOS Dock's order:
1. Finder, then your pinned apps and folders.
2. A divider, then open apps that aren't pinned and aren't in a PocketDock folder.
3. A divider, then your pinned folders and files (Downloads, OneDrive, projects…), then the Trash.

Apps that live in a PocketDock folder never get their own tile: their folder shows the running dot.

**Using it**
- **Magnification:** icons grow around the pointer and push their neighbors aside, like the macOS Dock.
- **Clicking:** apps open or come to the front, folders and stacks open their popover above the tile,
  files open, the Trash opens.
- **Right-click a tile:**
  - Apps: **Keep in Dock** / **Remove from Dock**, **Show in Finder**, **Show** / **Hide**, **Quit**.
  - PocketDock folders: **Edit Folder…**, **Remove from Dock**.
  - Stacks: **Folder Settings…**, **Open in Finder**, **Open In ▸**, **Remove from Dock**.
  - Files: **Open**, **Show in Finder**, **Remove from Dock**.
  - Every menu also has **Undo/Redo** (when available), **Add Folder to Dock…**, **Dock Settings…**
    and **Turn Off PocketDock Dock**.
- **Rearranging:** drag a tile along the dock. Others slide aside; let go to drop it. Tiles stay
  within their section, and Finder and the Trash don't move.
- **Removing:** drag a pinned app or folder off the dock and let go. The cursor turns into a puff of
  smoke when letting go will remove it.
- **Pinning by dropping:** drop an app anywhere along the left section, or a folder on the right
  section, and it's pinned where you let go. A gap with its icon shows where it will land.
- **Other drops:** documents dropped on an app open with it; anything dropped on a PocketDock folder
  is added to it; anything dropped on the Trash is moved to the Trash.

**Layout**
- Position (left, bottom, right), size, magnification and auto-hide are in **Dock Settings**. They
  start out matching your macOS Dock's settings.
- With auto-hide on, push the pointer against the dock's screen edge to show it. It slides away half
  a second after you leave.
- If the dock wouldn't fit, its icons shrink, as the macOS Dock does.
- **Show dock on › Display with pointer:** with several displays, push the pointer against the dock
  edge of another display and the dock moves there. Only outer edges count, so crossing between
  side-by-side displays doesn't move it. **Main display** keeps it on the display with the menu bar.

**Keyboard and VoiceOver**

Press **⌃⌥D** from any app to put the dock in keyboard mode. It slides in if hidden and selects the
first tile.

| Key | Action |
|---|---|
| ← → (↑ ↓ for a side dock), Tab / ⇧Tab | Move between tiles |
| A letter | Jump to the next tile whose name starts with it |
| Return or Space | Open the tile |
| ⇧F10 or ⌃Return | Open the tile's menu |
| Esc, or clicking elsewhere | Leave keyboard mode |

A focus ring and the tile's name follow the selection. VoiceOver announces each tile as you move
("Safari, running"), and every tile offers **Open** and **Show Menu** actions. ⌃F3, the macOS Dock's
own shortcut, can't be used: macOS keeps it for its own Dock.

**Turning it off:** **Turn Off PocketDock Dock** (right-click the dock) or **Use PocketDock as Dock**
again in the menu bar menu. The macOS Dock comes back exactly as you had it.

**How hiding works, and why it's safe**
- PocketDock hides the macOS Dock by turning on its auto-hide with a 1000-second delay, after saving
  your own auto-hide settings.
- **Quitting PocketDock** puts your settings back, so the macOS Dock returns.
- **If PocketDock crashes or is force-quit**, a tiny watcher process it starts alongside itself puts
  your settings back within about half a second. You'll see two "PocketDock" processes in Activity
  Monitor; the second is the watcher, and it uses almost nothing.
- **Starting PocketDock again** hides the macOS Dock again, as long as the option is still on.

### Real folders in the dock (stacks)

Folders like Downloads, OneDrive or a project directory can sit on the right of the dock, as in the
macOS Dock.

- **Add one:** **Add Folder to Dock…** (menu bar menu, dock right-click menu, or Dock Settings), then
  pick one or more folders. Or drop a folder onto the right section of PocketDock's dock.
- **Click it** to open its contents in a popover. Up to 200 items, and it updates live as files
  arrive or change.
- **Folder settings:** the **≡** button in its popover, or right-click › **Folder Settings…**:

| Setting | Options |
|---|---|
| **Sort by** | Date Added, Date Modified, Name, Kind |
| **Folders first** | Subfolders before files |
| **Grid** | 3 × 3, 4 × 3, 4 × 4, 5 × 4 |
| **Open folders with** | Finder, or an installed editor or terminal ([see below](#project-folders-and-git)) |
| **Show in dock as** | Folder (the Finder icon) or Contents Preview (a tile of its first items) |
| **Tint** | None or a preset color |
| **Remove from Dock** | Unpins it; nothing inside is touched |

New folders default to sorting by name with folders first; Downloads defaults to newest first.

### Project folders and git

Pin your projects directory and every repository inside it gets developer extras.

- **Git status:** each repository in the popover shows its branch, an orange dot if it has
  uncommitted changes, and ↑/↓ counts if it's ahead of or behind its remote. PocketDock reads this
  with `git status` in the background, only when the folder is open: up to 60 repositories, giving
  up on any that takes longer than 2 seconds. It never waits on a password prompt. It only runs git
  when Xcode or the Command Line Tools are installed, so it never triggers macOS's install prompt.
- **Open In ▸:** right-click a folder in a popover, or a stack tile in the dock, to open it in an
  installed editor or terminal. PocketDock recognizes Visual Studio Code, Cursor, Zed, Sublime
  Text, IntelliJ IDEA (and CE), Rider, WebStorm, PyCharm, Terminal, iTerm, Ghostty and Warp, and
  lists only the ones you have.
- **Open folders with:** set this in the folder's settings, for example to Visual Studio Code, and
  clicking a repository opens it straight in that app.

### Undo

Most changes can be undone, from one shared history of the last 50 changes:

- **Folder edits:** adding, removing and reordering items, deleting or creating folders, importing a
  layout, and changing an icon, tint or grid. Undoing the delete of a folder that was in the Dock
  puts it back in the Dock too. Renames use the text field's own undo.
- **Dock changes:** rearranging tiles, Keep in Dock / Remove from Dock, dragging a tile off, removing
  a pinned folder, and dropping an app or folder to pin it.

Undo with **⌘Z** (redo with **⇧⌘Z**) in the editor or a popover, or with the **Undo …** item at the
top of the menu bar menu and the dock's right-click menu. Those items exist because PocketDock is
usually not the active app, so ⌘Z wouldn't reach it. The history is cleared when PocketDock quits.

### The menu bar menu

Click the grid icon in the menu bar. Depending on what's available, it contains:

- **Undo …** / **Redo …**
- **Folder Changes Not Saved — Try Again** (only if saving fails; see [Troubleshooting](#troubleshooting))
- Each of your folders, with a submenu: **Open**, **Edit…**, **Add to Dock** / **Remove from Dock**, **Delete…**
- **Search Folders** (the launcher, with its shortcut shown)
- **New Folder** (⌘N) and **New Folder from Installed Apps ›**
- **Edit Folders…** (⌘,)
- **Update Dock Names** (only when a renamed folder needs it)
- **Use PocketDock as Dock**, **Dock Settings…**, **Convert My Dock…**, **Add Folder to Dock…**
- **Export Layout…**, **Import Layout…**
- **Launch at Login**
- **Quit PocketDock** (⌘Q)

### Backing up and moving your folders

- **Export Layout…** saves all your folders to a JSON file.
- **Import Layout…** loads one. A folder with the same ID is replaced; others are added. PocketDock
  then offers to add the imported folders to the Dock.

To move to another Mac, export, copy the file over, install PocketDock there, and import. Apps and
files are stored by path, so items that live elsewhere on the other Mac show a warning triangle.

PocketDock also protects your folders automatically. See [Where your data lives](#where-your-data-lives).

### Launch at Login

Tick **Launch at Login** in the menu bar menu. PocketDock must be in `/Applications`. The first time,
macOS may ask you to approve it in **System Settings › General › Login Items**.

---

## Keyboard shortcuts

**Anywhere**

| Shortcut | Action | Change it in |
|---|---|---|
| ⌥Space | Launcher | Dock Settings › Launcher shortcut |
| ⌃⌥1 … ⌃⌥9 | Open folder 1–9 | Dock Settings › Folder shortcuts |
| ⌃⌥D | PocketDock's dock in keyboard mode (when it's on) | — |

**Popover:** see [Opening a folder](#opening-a-folder-the-popover).
**PocketDock's dock in keyboard mode:** see [Keyboard and VoiceOver](#replacing-the-macos-dock).

**Editor and settings windows**

| Shortcut | Action |
|---|---|
| ⌘Z / ⇧⌘Z | Undo / redo |
| ⌘W | Close the window |
| ⌘Q | Quit PocketDock |
| ⌘C ⌘V ⌘X ⌘A | Copy, paste, cut, select all in text fields |

These global shortcuts use macOS's standard hotkey API: they need no Accessibility permission and
don't see any other typing. If another app already owns a combination, that app wins; pick a
different one in Dock Settings.

---

## Settings reference

**Dock Settings** (menu bar menu, or right-click PocketDock's dock):

| Setting | Options | Notes |
|---|---|---|
| Use PocketDock as Dock | On / Off | Hides the macOS Dock and shows PocketDock's |
| Size | 24–128 points | Icons shrink further if the dock wouldn't fit |
| Magnification | On / Off | |
| Magnified size | Icon size up to 128 | |
| Position on screen | Left, Bottom, Right | |
| Show dock on | Main display, Display with pointer | |
| Automatically hide and show the Dock | On / Off | |
| Show open apps that aren't in the Dock | On / Off | |
| Launcher shortcut | ⌥Space, ⌃⌥Space, ⇧⌥Space, Off | |
| Folder shortcuts | ⌃⌥ 1–9, ⌥ 1–9, Off | |
| Add Folder to Dock… | | Pins real folders as stacks |

The first time, size, magnification, position and auto-hide are copied from your macOS Dock.

**Folder** settings are in the [editor](#editing-a-folder); **stack** settings are in
[Folder Settings](#real-folders-in-the-dock-stacks).

---

## Where your data lives

| What | Where |
|---|---|
| Your folders | `~/Library/Application Support/PocketDock/folders.json` |
| Previous version of that file | `~/Library/Application Support/PocketDock/folders.json.bak` |
| The tiny Dock apps for each folder | `~/Library/Application Support/PocketDock/Folders/<folder ID>/<Name>.app` |
| Images chosen as folder icons | `~/Library/Application Support/PocketDock/Images/` |
| Website icons for links | `~/Library/Application Support/PocketDock/Link Icons/` |
| Dock backups (from Convert My Dock) | `~/Library/Application Support/PocketDock/Dock Backups/` |
| Settings | macOS preferences domain `com.pocketdock.app` |

**How your folders are protected**
- Every save writes the whole file atomically, after copying the previous good version to
  `folders.json.bak`.
- If a save fails, PocketDock shows an alert once, puts a warning with **Try Again** in the editor
  and the menu bar menu, and retries with every change.
- If `folders.json` can't be read, it's set aside as `folders.unreadable-<date>.json`, never
  overwritten, and PocketDock restores the backup, losing at most your last change.

**What PocketDock changes outside its own folder**
- The macOS Dock's list of pinned items, when you add or remove a folder, rearrange or pin in
  PocketDock's dock, or convert your Dock.
- The macOS Dock's auto-hide setting and delay, while PocketDock's dock replaces it (restored when
  you turn it off or quit).

---

## Privacy and permissions

- **No special permissions.** No Accessibility, Screen Recording, Full Disk Access or Automation
  prompts. The global shortcuts use macOS's hotkey API, and PocketDock's dock follows the pointer
  through standard mouse events.
- **Network:** PocketDock only connects to the internet to fetch website icons for links you add,
  through macOS's own link-preview service, and only from that website itself; no third-party icon
  service is involved. Icons are cached, so each site is asked once.
- **No analytics or tracking.** Nothing is sent anywhere else.
- **Local tools:** git status runs your local `git` on your repositories, and nothing leaves your Mac.

---

## Troubleshooting

**The macOS Dock disappeared and PocketDock isn't running.**
Open PocketDock and turn off **Use PocketDock as Dock**, or quit it normally: either restores your
Dock. If PocketDock won't start, run this to bring the Dock back right away:
```bash
defaults delete com.apple.dock autohide-delay; killall Dock
```

**macOS says PocketDock "can't be opened", "can't be verified" or is "damaged".**
Releases aren't notarized. See [Opening it the first time](#opening-it-the-first-time).

**Homebrew says "Refusing to load cask … from untrusted tap".**
Run `brew trust revax-2007/pocketdock`, then install again.

**Homebrew says "It seems there is already an App at '/Applications/PocketDock.app'".**
You installed it another way before. Quit PocketDock, then run
`brew install --cask --force pocketdock`.

**⌘Space doesn't find PocketDock.**
Make sure it's in `/Applications` (run `scripts/install.sh` when building from source).

**Opening PocketDock seems to do nothing.**
It lives in the menu bar. Look for the grid icon; opening it again from Spotlight shows the editor.

**A shortcut does nothing.**
Another app may own that combination. Choose a different one in Dock Settings.

**A folder's Dock name didn't change after renaming.**
Click **Update Dock Name** in the editor; the Dock only reads names when it starts.

**A folder's Dock icon shows a question mark.**
Its tiny app was removed, for example by deleting PocketDock's data folder. Remove the tile from the
Dock, then use **Add to Dock** in the editor again.

**An item shows a warning triangle.**
It no longer exists at its saved path. Remove it, or add it again from its new location.

**Launch at Login won't turn on.**
PocketDock must be in `/Applications`; then check **System Settings › General › Login Items**.

**"Folder Changes Not Saved".**
PocketDock couldn't write `~/Library/Application Support/PocketDock`, usually because of a full disk
or changed permissions. Fix the cause and click **Try Again**. Your changes are kept in memory meanwhile.

**I want my old Dock back after converting.**
Run the command shown at the end of Convert My Dock, or pick a backup from
`~/Library/Application Support/PocketDock/Dock Backups/`:
```bash
defaults import com.apple.dock ~/Library/Application\ Support/PocketDock/Dock\ Backups/<file>.plist && killall Dock
```

**Git status doesn't show for my repositories.**
It needs Xcode or the Command Line Tools (`xcode-select --install`). Only folders containing a `.git`
entry count, and only the first 60 in a folder are checked.

---

## Uninstalling

Whichever way you installed it, do steps 1–3 first, while PocketDock is still running.

1. If PocketDock's dock is on, turn off **Use PocketDock as Dock** so the macOS Dock comes back.
2. Untick **Launch at Login**.
3. Remove PocketDock's folders from the Dock (drag them out, or **Remove from Dock** in the editor).
   Otherwise they'd remain as question-mark icons.
4. Quit PocketDock.
5. Delete the app and its data:
   ```bash
   rm -r /Applications/PocketDock.app
   rm -r ~/Library/Application\ Support/PocketDock
   defaults delete com.pocketdock.app
   ```

**If you installed it with Homebrew,** replace steps 4 and 5 with one of these:

```bash
brew uninstall --cask pocketdock          # removes the app, keeps your folders
brew uninstall --cask --zap pocketdock    # also deletes your folders and settings
```

Either one quits PocketDock first, which brings the macOS Dock back if PocketDock's dock was on.

---

## Limitations

- **No notification badges** on PocketDock's dock: macOS doesn't let other apps read them.
- **No minimized windows** in PocketDock's dock: macOS gives other apps no access to them.
- **Windows can extend under PocketDock's dock** when auto-hide is off: unlike the macOS Dock, it
  can't reserve screen space.
- **Dragging onto a hidden dock** may not slide it out; reveal it first, then drag.
- **Unsigned releases:** the first launch of a downloaded copy needs one extra step (see
  [Opening it the first time](#opening-it-the-first-time)).
- **Apple silicon only** for Homebrew and releases: Intel Macs need to build from source.
- **No auto-update:** install new versions by hand.

---

## Development

### Building from source

```bash
git clone https://github.com/ReVax-2007/PocketDock.git
cd PocketDock
scripts/test.sh        # run the tests
scripts/install.sh     # build, install to /Applications and launch
```

PocketDock is a Swift package (`Package.swift`, Swift tools 6.0, macOS 14 deployment target) with
no third-party dependencies. You can open `Package.swift` in Xcode, but the app bundle is assembled
by `scripts/build-app.sh`, not by Xcode.

### Scripts

| Script | What it does |
|---|---|
| `scripts/install.sh` | Builds a release app, quits the running copy, moves the new app to `/Applications`, registers and opens it |
| `scripts/build-app.sh [debug\|release]` | Builds `build/PocketDock.app`: both executables, `Info.plist`, a generated app icon, ad-hoc signed with the hardened runtime. `VERSION` and `BUILD_NUMBER` stamp the version; `SIGN_IDENTITY` signs with a real certificate |
| `scripts/test.sh` | Runs the test suite. With only the Command Line Tools installed, it adds the paths swift-testing needs |
| `scripts/release.sh` | Developer ID signing, notarization and stapling on your own Mac (see [Signing](#signing-and-notarization)) |
| `scripts/check-release-tag.sh <tag> [commit]` | Checks a version tag before release (see [Making a release](#making-a-release)) |

### Tests

```bash
scripts/test.sh
```

The suite (Swift Testing, about 80 tests in `Tests/PocketDockTests/`) covers storage and recovery,
undo, Dock pinning and restoring, icon rendering, the dock's layout, magnification and hit-testing,
keyboard navigation, drop handling, stacks, smart folders, git status parsing, file watching, link
icons, shortcuts and more. Tests that touch Dock settings use throwaway preference domains, so they
never change your real Dock.

### Project layout

```
Package.swift
Resources/Info.plist                 app bundle metadata, URL scheme, exported drag type
Sources/FolderLauncher/main.swift     the tiny executable inside every Dock folder app
Sources/PocketDock/
  App/            main.swift (also the crash-watcher and app-icon modes), AppDelegate (wiring, windows, URL scheme)
  Models/         DockFolder, FolderItem, GridSize, FolderIcon, RGBAColor, SmartRule, AppPaths
  ViewModels/     FolderStore (persistence, undo), FoldersViewModel (user actions), PopoverViewModel,
                  DockBarModel (PocketDock's dock contents and actions), DockBarSettings, StackSettingsStore
  Services/       DockHelperService (Dock folder apps), DockPinService (Dock's pinned lists),
                  SystemDockHider + DockRestoreWatcher (hiding and restoring the macOS Dock),
                  IconCompositor (icons and .icns), HotKeyService, FileWatcher (FSEvents),
                  StackLoader, SmartFolderService, AppCatalog (installed apps and templates),
                  LauncherCatalog, LinkIconStore, GitStatus, DevApps, DockConversion,
                  RunningApps, StatusMenuController
  Views/
    Popover/      the folder popover: panel, grid, cells, drag source, placement
    DockBar/      PocketDock's dock: controller (events, auto-hide, keyboard), view, geometry, keyboard rules
    Editor/       folder editor, Dock Settings, folder (stack) settings, Convert Your Dock
    Shared/       folder icon and app icon views
Tests/PocketDockTests/PocketDockTests.swift
scripts/                             build, install, test, release
.github/                             workflows and Dependabot
```

### How it works

**Dock folders.** The macOS Dock only shows apps, files and folders, so each PocketDock folder gets
a tiny app at `~/Library/Application Support/PocketDock/Folders/<id>/<Name>.app`. It contains
`FolderLauncher` (copied from PocketDock.app), an `Info.plist` holding the folder's ID, and a
generated `FolderIcon.icns`. Clicking it in the Dock runs `FolderLauncher`, which opens
`pocketdock://open/<id>` and exits. PocketDock receives the link, reads the pointer position (still
over the icon) and the Dock's side, and opens the popover there.

**Icons.** `FolderIconView` (SwiftUI) draws the icon; `IconCompositor` renders it with
`ImageRenderer` at every size into an `.icns`. Each icon is also applied as the folder app's Finder
custom icon, which makes the Dock redraw it without a relaunch. The folder apps aren't code-sealed:
the copied launcher keeps its own signature, and a sealed bundle stops launching once a custom icon
is added.

**URL scheme.** `pocketdock://open/<folder-id>` opens a folder, `pocketdock://edit/<folder-id>` edits
one, and `pocketdock://settings` opens Dock Settings.

**PocketDock's dock.** A borderless panel at the Dock's window level. `DockBarGeometry` computes
every tile's position and size, including magnification, and is used both for drawing and for
hit-testing, so what you see is what you click. The panel ignores the mouse except over the bar
itself, so clicks elsewhere reach the windows and popovers underneath. It reacts to pointer movement
instead of polling, so it does no work while the pointer is still.

**Watching for changes.** FSEvents (`FileWatcher`) watches the Dock's preferences file, the Trash,
pinned folders and the Applications folders. It works by path and never opens folders, which matters
for cloud folders like OneDrive. Folder contents are always read off the main thread.

**Hiding the macOS Dock.** `SystemDockHider` saves your auto-hide settings in PocketDock's
preferences, together with the ID of the PocketDock process that hid the Dock. `DockRestoreWatcher`
is the same executable started with `--restore-dock-after <pid>`. It waits for that process to exit
and restores the settings if they still belong to it, so a stale watcher can't undo a newer
PocketDock.

### Continuous integration

GitHub Actions (`.github/workflows/`):

- **Tests** (`tests.yml`): runs `scripts/test.sh` and builds the app on `macos-15` for every push to
  `main` and every pull request. A newer push cancels an older run (macOS minutes count 10× on a
  private repository).
- **Release** (`release.yml`): see below.
- **Dependabot** (`dependabot.yml`): monthly updates for the GitHub Actions used.

`main` is protected: pull requests need the **test** check to pass, and direct pushes, force-pushes
and deleting `main` are blocked, for administrators too.

### Making a release

Push a version tag from `main`:

```bash
git switch main && git pull
scripts/check-release-tag.sh v1.2.0 main   # optional: check it first
git tag v1.2.0 && git push origin v1.2.0
```

The **Release** workflow:
1. **Checks the tag.** It must be a plain version (`v1.2.0`), on `main`, on a commit no other version
   tag points at, and newer than every existing release. A refused tag is deleted and nothing is
   published.
2. Runs the tests.
3. Builds the app stamped with the tag's version and the run number.
4. Signs and notarizes it, if Developer ID secrets are set.
5. Zips it with a SHA-256 checksum and publishes a GitHub Release with generated notes.

Then [update the Homebrew cask](#updating-the-homebrew-cask) so `brew upgrade` picks it up.

Pull requests that change the release pipeline get a dry run: the same build, uploaded as a workflow
artifact, with nothing published.

### Signing and notarization

Releases are ad-hoc signed by default, which is why the first launch needs
[an extra step](#opening-it-the-first-time). To
sign with a Developer ID and notarize (this needs a paid Apple Developer Program membership):

**In GitHub Actions**, add these repository secrets:

| Secret | Value |
|---|---|
| `DEVELOPER_ID_CERT_P12` | Base64 of your "Developer ID Application" certificate exported as `.p12` |
| `DEVELOPER_ID_CERT_PASSWORD` | That `.p12`'s password |
| `DEVELOPER_ID` | The certificate's name, `Developer ID Application: Your Name (TEAMID)` |
| `NOTARY_KEY_P8` | Base64 of an App Store Connect API key (`.p8`) |
| `NOTARY_KEY_ID`, `NOTARY_ISSUER_ID` | That key's ID and issuer ID |

The next release is then signed, notarized and stapled automatically.

**On your own Mac:**
```bash
xcrun notarytool store-credentials pocketdock-notary   # once; prompts for your Apple credentials
DEVELOPER_ID="Developer ID Application: Your Name (TEAMID)" NOTARY_PROFILE=pocketdock-notary scripts/release.sh
```

### Contributing changes

1. Branch from `main`: `git switch -c feature/my-change`.
2. Make the change, with tests, and run `scripts/test.sh`.
3. Run `scripts/install.sh` and check the change in the real app.
4. Push the branch and open a pull request. It can merge once the **test** check passes.
5. To ship it, [make a release](#making-a-release).

### Updating the Homebrew cask

The cask in [ReVax-2007/homebrew-pocketdock](https://github.com/ReVax-2007/homebrew-pocketdock)
tracks one version at a time. After a release is published:

1. In `Casks/pocketdock.rb`, set `version` to the new version and `sha256` to the checksum from the
   release's `PocketDock-<version>.zip.sha256`.
2. Check it: `brew audit --cask --online revax-2007/pocketdock/pocketdock`.
3. Try it without touching `/Applications`:
   `brew install --cask --appdir=/tmp/pocketdock-test revax-2007/pocketdock/pocketdock`, then
   `brew uninstall --cask pocketdock`.
4. Commit and push it to the tap.

---

## License

PocketDock is source-available, not open source. You may use it for any purpose, study the code and
change it for yourself, and contribute changes back through pull requests. You may not sell it or
redistribute it, original or modified; link people to this repository instead. See
[LICENSE](LICENSE) for the full terms.
