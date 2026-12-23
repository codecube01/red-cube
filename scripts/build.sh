#!/bin/zsh
# Builds build/RedCube.app and signs it ad hoc.
set -euo pipefail
cd "${0:A:h}/.."
# A separate scratch path lets the build run next to the tests.
swift build -c release --scratch-path .build/app
APP=build/RedCube.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/app/release/RedCube "$APP/Contents/MacOS/RedCube"
# The symbol table holds full paths of the source files, with the name of the user.
strip -S -x "$APP/Contents/MacOS/RedCube"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp -R Resources/AppIcon.icns Resources/en.lproj Resources/ru.lproj "$APP/Contents/Resources/"
codesign --force --sign - "$APP"
codesign --verify --strict "$APP"
echo "Built $APP"
