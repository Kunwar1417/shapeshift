#!/bin/zsh
# Runs the test suite. With only the Command Line Tools installed (no Xcode.app), Swift Testing lives
# outside the default search paths and its Foundation overlay ships without a module, so point the
# compiler at it and disable cross-import overlays.
set -euo pipefail
cd "$(dirname "$0")/.."
F=/Library/Developer/CommandLineTools/Library/Developer/Frameworks
if [[ -d "$F/Testing.framework" ]]; then
  exec swift test \
    -Xswiftc -F -Xswiftc "$F" -Xswiftc -Xfrontend -Xswiftc -disable-cross-import-overlays \
    -Xlinker -F -Xlinker "$F" -Xlinker -rpath -Xlinker "$F" "$@"
else
  exec swift test "$@"
fi
