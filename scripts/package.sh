#!/bin/zsh
# Builds the app and packs it into build/RedCube-<version>-arm64.dmg.
set -euo pipefail
cd "${0:A:h}/.."
scripts/build.sh
APP=build/RedCube.app
VERSION=$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$APP/Contents/Info.plist")
DMG="build/RedCube-$VERSION-arm64.dmg"
STAGE=$(mktemp -d)
trap 'rm -rf "$STAGE"' EXIT
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"
hdiutil create -quiet -ov -volname RedCube -srcfolder "$STAGE" -format UDZO "$DMG"
echo "Packed $DMG"
