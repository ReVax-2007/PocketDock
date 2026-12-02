#!/bin/bash
# Builds build/PocketDock.app (ad-hoc signed). Usage: scripts/build-app.sh [debug|release]
set -euo pipefail
cd "$(dirname "$0")/.."

CONFIG="${1:-release}"
swift build -c "$CONFIG" --product PocketDock
swift build -c "$CONFIG" --product FolderLauncher
BIN="$(swift build -c "$CONFIG" --show-bin-path)"

APP="build/PocketDock.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp "$BIN/PocketDock" "$BIN/FolderLauncher" "$APP/Contents/MacOS/"
"$BIN/PocketDock" --write-app-icon "$APP/Contents/Resources/AppIcon.icns"

# Signed like a release (hardened runtime), ad hoc unless SIGN_IDENTITY is set, so problems the
# runtime would cause show up during development. The launcher is signed on its own first: it is
# copied into every folder bundle and must stay valid outside PocketDock.app.
IDENTITY="${SIGN_IDENTITY:--}"
TIMESTAMP=$([ "$IDENTITY" = "-" ] && echo "--timestamp=none" || echo "--timestamp")
codesign --force --options runtime "$TIMESTAMP" --sign "$IDENTITY" "$APP/Contents/MacOS/FolderLauncher"
codesign --force --options runtime "$TIMESTAMP" --sign "$IDENTITY" "$APP"
codesign --verify --strict "$APP"
echo "Built $APP"
