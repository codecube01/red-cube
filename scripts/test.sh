#!/bin/zsh
# Runs the tests with Command Line Tools only: Swift Testing needs these paths without Xcode.
set -euo pipefail
cd "${0:A:h}/.."
D="$(xcode-select -p)/Library/Developer"
F="$D/Frameworks"; L="$D/usr/lib"
exec swift test -Xswiftc -F -Xswiftc "$F" -Xlinker -F -Xlinker "$F" \
  -Xlinker -rpath -Xlinker "$F" -Xlinker -rpath -Xlinker "$L" "$@"
