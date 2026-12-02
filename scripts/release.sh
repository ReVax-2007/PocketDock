#!/bin/bash
# Builds a Developer ID-signed, notarized, stapled PocketDock and zips it for distribution.
#
# One-time setup (needs a paid Apple Developer Program membership):
#   1. Create a "Developer ID Application" certificate in Xcode or developer.apple.com.
#   2. Save notarization credentials in your keychain (you'll be prompted; nothing is stored here):
#        xcrun notarytool store-credentials pocketdock-notary
#
# Usage:
#   DEVELOPER_ID="Developer ID Application: Your Name (TEAMID)" NOTARY_PROFILE=pocketdock-notary scripts/release.sh
set -euo pipefail
cd "$(dirname "$0")/.."

: "${DEVELOPER_ID:?Set DEVELOPER_ID to your \"Developer ID Application: …\" certificate name}"
: "${NOTARY_PROFILE:?Set NOTARY_PROFILE to the name used with notarytool store-credentials}"

SIGN_IDENTITY="$DEVELOPER_ID" scripts/build-app.sh release
APP="build/PocketDock.app"
VERSION=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" "$APP/Contents/Info.plist")
ZIP="build/PocketDock-$VERSION.zip"

ditto -c -k --keepParent "$APP" "$ZIP"
echo "Submitting to Apple for notarization (usually a few minutes)…"
xcrun notarytool submit "$ZIP" --keychain-profile "$NOTARY_PROFILE" --wait

xcrun stapler staple "$APP"
rm "$ZIP"
ditto -c -k --keepParent "$APP" "$ZIP"   # re-zip so the download carries the stapled ticket

spctl --assess --type execute --verbose=2 "$APP"
echo "Ready to distribute: $ZIP"
