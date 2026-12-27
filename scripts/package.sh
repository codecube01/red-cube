#!/bin/zsh
# Builds the app and packs it into build/RedCube-<version>-arm64.dmg, and into a .zip for updates.
set -euo pipefail
cd "${0:A:h}/.."
scripts/build.sh
APP=build/RedCube.app
if grep -rqaF "$HOME" "$APP"; then
    echo "The app contains paths of this Mac, not packing it" >&2
    exit 1
fi
VERSION=$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$APP/Contents/Info.plist")
DMG="build/RedCube-$VERSION-arm64.dmg"
STAGE=$(mktemp -d)
trap 'rm -rf "$STAGE"' EXIT
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"
hdiutil create -quiet -ov -volname RedCube -srcfolder "$STAGE" -format UDZO "$DMG"
ZIP="${DMG%.dmg}.zip"
rm -f "$ZIP"
ditto -c -k --keepParent --norsrc --noextattr "$APP" "$ZIP"
echo "Packed $DMG and $ZIP"
