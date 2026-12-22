#!/bin/bash
# Builds Passdrill from source, verifies the signed app, then installs it to
# ~/Applications/Passdrill.app. The previous copy is moved to the Trash only
# after the new build has compiled and passed codesign verification.
set -euo pipefail

cd "$(dirname "$0")"
NATIVE_DIR="$(pwd)"
APP_SRC="$(cd .. && pwd)/dist/Passdrill.app"
APP_DIR="$HOME/Applications/Passdrill.app"

if ! xcrun --find swiftc >/dev/null 2>&1; then
  echo "Apple Command Line Tools are required."
  echo "Run: xcode-select --install"
  exit 1
fi

"$NATIVE_DIR/build.sh"

if [ ! -x "$APP_SRC/Contents/MacOS/Passdrill" ]; then
  echo "Build did not produce an executable."
  exit 1
fi

codesign --verify --strict "$APP_SRC"

echo ""
echo "Installing to $APP_DIR ..."
mkdir -p "$HOME/Applications"

# Quit any running copy so the replacement is clean (only our own app).
if pgrep -x Passdrill >/dev/null 2>&1; then
  osascript -e 'tell application id "com.sollama123.passdrill" to quit' >/dev/null 2>&1 || true
  sleep 1
  pkill -x Passdrill >/dev/null 2>&1 || true
  sleep 0.5
fi

if [ -e "$APP_DIR" ]; then
  echo "Moving the previous Passdrill.app to the Trash."
  mkdir -p "$HOME/.Trash"
  mv "$APP_DIR" "$HOME/.Trash/Passdrill-$(date +%Y%m%d-%H%M%S).app"
fi

ditto "$APP_SRC" "$APP_DIR"
# Leave one copy, so Spotlight does not list Passdrill twice.
rm -rf "$APP_SRC"

echo ""
echo "=========================================="
echo "       Passdrill installation complete"
echo "=========================================="
echo ""
echo "Installed at:"
echo "$APP_DIR"
echo ""
echo "Opening Passdrill..."
echo ""

open "$APP_DIR"
