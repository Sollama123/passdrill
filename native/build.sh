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

echo "Compiling Passdrill (Apple silicon and Intel)..."
for arch in arm64 x86_64; do
  xcrun swiftc -O -swift-version 5 -target "$arch-apple-macos12.0" \
    "$NATIVE_DIR"/*.swift -o "$BUILD_DIR/Passdrill-$arch"
done
xcrun lipo -create "$BUILD_DIR/Passdrill-arm64" "$BUILD_DIR/Passdrill-x86_64" \
  -output "$APP/Contents/MacOS/Passdrill"

cp "$NATIVE_DIR/Info.plist" "$APP/Contents/Info.plist"
printf 'APPL????' > "$APP/Contents/PkgInfo"

echo "Signing Passdrill (ad-hoc, hardened runtime, sandbox entitlement only)..."
codesign \
  --force \
  --sign - \
  --options runtime \
  --entitlements "$NATIVE_DIR/Passdrill.entitlements" \
  "$APP"

codesign --verify --strict --verbose=2 "$APP"

echo "Built: $APP"
