#!/bin/zsh
# Checks this Mac, builds Shapeshift, copies it to /Applications and opens it.
# Install somewhere else with: INSTALL_DIR=~/Applications scripts/install.sh
set -euo pipefail
cd "$(dirname "$0")/.."

DEST="${INSTALL_DIR:-/Applications}"
TARGET="$DEST/Shapeshift.app"
fail() { print -u2 -- "\n✗ $1"; exit 1; }

macos="$(sw_vers -productVersion)"
(( ${macos%%.*} >= 26 )) || fail "Shapeshift needs macOS 26 or later. This Mac has macOS $macos."

if ! xcode-select -p >/dev/null 2>&1; then
  xcode-select --install >/dev/null 2>&1 || true
  fail "Apple's Command Line Tools are missing. Finish the install window that just opened, then run this again."
fi

autoload -Uz is-at-least
swift_version="$(swift --version 2>/dev/null | sed -nE 's/.*Swift version ([0-9.]+).*/\1/p' | head -1)"
sdk_version="$(xcrun --sdk macosx --show-sdk-version 2>/dev/null || true)"
if ! is-at-least 6.2 "${swift_version:-0}" || ! is-at-least 26 "${sdk_version:-0}"; then
  fail "Your developer tools are too old (Swift ${swift_version:-?}, SDK ${sdk_version:-?}).
  Shapeshift needs Swift 6.2 and the macOS 26 SDK. Update them in System Settings › General › Software Update."
fi

[[ "$(uname -m)" == arm64 ]] || print "Note: Shapeshift has only been tested on Apple Silicon."

print "Building Shapeshift. The first build can take a few minutes…"
scripts/build-app.sh

mkdir -p "$DEST"
[[ -w "$DEST" ]] || fail "Can't write to $DEST. Try: INSTALL_DIR=~/Applications scripts/install.sh"
# Quit the installed copy, if it's running, before replacing it.
pkill -f "^$TARGET/Contents/MacOS/Shapeshift" 2>/dev/null && sleep 1 || true
rm -rf "$TARGET"
cp -R build/Shapeshift.app "$TARGET"
open "$TARGET"

print "\n✓ Installed in $DEST. Look for the ghost in your menu bar."
print "  Select a file in Finder and press ⌥Space (Option + Space)."
