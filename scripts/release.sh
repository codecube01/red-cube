#!/bin/zsh
# Publishes a version to everyone: scripts/release.sh 0.2.0
# Tests, builds, signs the update with the key from the keychain (macOS asks to allow it), pushes and makes a GitHub release.
set -euo pipefail
cd "${0:A:h}/.."
VERSION=${1:-}
PLIST=Resources/Info.plist
fail() { echo "$1" >&2; exit 1 }
[[ "$VERSION" =~ '^[0-9]+\.[0-9]+\.[0-9]+$' ]] || fail "Usage: scripts/release.sh 1.2.3"
[[ -z "$(git status --porcelain)" ]] || fail "Commit or put away the changes first"
[[ "$(git branch --show-current)" == main ]] || fail "Releases are made from main"
git fetch -q --tags origin main
[[ "$(git rev-parse HEAD)" == "$(git rev-parse origin/main)" ]] || fail "main differs from origin/main"
LAST=$(git tag -l 'v*' | sed 's/^v//' | sort -V | tail -1)
[[ "$VERSION" != "$LAST" && "$(printf '%s\n' "$LAST" "$VERSION" | sort -V | tail -1)" == "$VERSION" ]] || fail "The last version is $LAST"
gh auth status >/dev/null 2>&1 || fail "Run gh auth login first"

scripts/test.sh
# Until the push a failure leaves the repository as it was.
START=$(git rev-parse HEAD)
trap 'git reset -q --hard "$START"; git tag -d "v$VERSION" >/dev/null 2>&1; echo "Nothing was published" >&2' ERR
/usr/libexec/PlistBuddy -c "Set CFBundleShortVersionString $VERSION" -c "Set CFBundleVersion $(($(git rev-list --count HEAD) + 1))" "$PLIST"
scripts/package.sh
FILES=(build/RedCube-$VERSION-arm64.dmg build/RedCube-$VERSION-arm64.zip build/update.json)
security find-generic-password -s red-cube-update-key -w | swift scripts/sign_update.swift build/RedCube.app "$FILES[2]" "$FILES[3]"
git commit -qm "release: $VERSION" "$PLIST"
git tag "v$VERSION"
git push -q --atomic origin main "v$VERSION"
trap - ERR
# gh uploads the files to a draft and publishes it last, so nobody sees half a release.
gh release create "v$VERSION" $FILES --title "RedCube $VERSION" --generate-notes --verify-tag \
    || fail "v$VERSION is pushed but not published. Repeat: gh release create v$VERSION $FILES --generate-notes --verify-tag"
