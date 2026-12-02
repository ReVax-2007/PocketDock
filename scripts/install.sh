#!/bin/bash
# Builds PocketDock and moves it to /Applications, where Spotlight (⌘Space) ranks it as an app
# and Launch at Login works. Moving (not copying) leaves one registered copy for pocketdock:// links.
set -euo pipefail
cd "$(dirname "$0")/.."

scripts/build-app.sh release
osascript -e 'quit app id "com.pocketdock.app"' 2>/dev/null || true
pkill -x PocketDock 2>/dev/null || true
sleep 1

rm -rf /Applications/PocketDock.app
mv build/PocketDock.app /Applications/PocketDock.app
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f /Applications/PocketDock.app
open /Applications/PocketDock.app
echo "Installed /Applications/PocketDock.app"
