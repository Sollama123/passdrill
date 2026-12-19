#!/bin/bash
# Builds Passdrill.app from the Swift sources in this folder and ad-hoc signs
# it with the sandbox-only entitlements. Output: ../dist/Passdrill.app
set -euo pipefail

cd "$(dirname "$0")"
NATIVE_DIR="$(pwd)"
DIST_DIR="$(cd .. && pwd)/dist"
APP="$DIST_DIR/Passdrill.app"
BUILD_DIR="$NATIVE_DIR/.build"

if ! xcrun --find swiftc >/dev/null 2>&1; then
  echo "Apple Command Line Tools are required."
  echo "Run: xcode-select --install"
  exit 1
fi

mkdir -p "$BUILD_DIR"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

echo "Compiling Passdrill..."
MACOSX_DEPLOYMENT_TARGET=12.0 \
xcrun swiftc \
  -O \
  -swift-version 5 \
  -framework Cocoa \
  -framework Security \
  "$NATIVE_DIR/PasswordPolicy.swift" \
  "$NATIVE_DIR/PasswordGenerator.swift" \
  "$NATIVE_DIR/TrainingEngine.swift" \
  "$NATIVE_DIR/Settings.swift" \
  "$NATIVE_DIR/Views.swift" \
  "$NATIVE_DIR/main.swift" \
  -o "$APP/Contents/MacOS/Passdrill"

cp "$NATIVE_DIR/Info.plist" "$APP/Contents/Info.plist"
printf 'APPL????' > "$APP/Contents/PkgInfo"

echo "Signing Passdrill (ad-hoc, sandbox entitlement only)..."
codesign \
  --force \
  --sign - \
  --entitlements "$NATIVE_DIR/Passdrill.entitlements" \
  "$APP"

codesign --verify --strict --verbose=2 "$APP"

echo "Built: $APP"
