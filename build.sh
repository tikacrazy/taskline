#!/bin/bash
# Builds build/Taskline.app from source. Requires Xcode Command Line Tools (clang).
set -euo pipefail

APP_NAME="Taskline"
PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BUILD_DIR="$PROJECT_DIR/build"
APP_DIR="$BUILD_DIR/$APP_NAME.app"
MACOS_DIR="$APP_DIR/Contents/MacOS"
RESOURCES_DIR="$APP_DIR/Contents/Resources"
BUNDLE_ID="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$PROJECT_DIR/Info.plist")"
VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$PROJECT_DIR/Info.plist")"
ARCHS="${ARCHS:-arm64 x86_64}"

echo "==> Building $APP_NAME $VERSION ($ARCHS)"
rm -rf "$APP_DIR"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"

ARCH_FLAGS=()
for a in $ARCHS; do ARCH_FLAGS+=(-arch "$a"); done

echo "==> [1/3] Compiling"
clang -fobjc-arc -O2 -Wall \
    "${ARCH_FLAGS[@]}" \
    -mmacosx-version-min=12.0 \
    -framework Cocoa \
    -framework ApplicationServices \
    -framework ServiceManagement \
    -framework Carbon \
    -I"$PROJECT_DIR/src" \
    "$PROJECT_DIR"/src/*.m \
    -o "$MACOS_DIR/$APP_NAME"

echo "==> [2/3] Copying Info.plist and resources"
cp "$PROJECT_DIR/Info.plist" "$APP_DIR/Contents/Info.plist"
cp "$PROJECT_DIR/Resources/AppIcon.icns" "$RESOURCES_DIR/AppIcon.icns"
cp -R "$PROJECT_DIR"/Resources/*.lproj "$RESOURCES_DIR/"

echo "==> [3/3] Ad-hoc signing with a stable designated requirement"
# A stable requirement keeps the Accessibility permission valid across rebuilds.
codesign --force --deep --sign - -r="designated => identifier \"$BUNDLE_ID\"" "$APP_DIR"

echo "✅ Built $APP_DIR"
