#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")" && pwd)"
APP_NAME="Volume Scroll"
BUILD_DIR="$ROOT_DIR/build"
APP_BUNDLE="$BUILD_DIR/$APP_NAME.app"
INSTALL_PATH="/Applications/$APP_NAME.app"

rm -rf "$BUILD_DIR"
mkdir -p "$APP_BUNDLE/Contents/MacOS" "$APP_BUNDLE/Contents/Resources"

echo "Compiling $APP_NAME..."
swiftc \
    -O \
    -parse-as-library \
    -target "$(uname -m)-apple-macosx13.0" \
    -framework Cocoa \
    -framework CoreAudio \
    -framework AudioToolbox \
    -framework ApplicationServices \
    -framework ServiceManagement \
    "$ROOT_DIR"/Sources/*.swift \
    -o "$APP_BUNDLE/Contents/MacOS/$APP_NAME"

cp "$ROOT_DIR/Info.plist" "$APP_BUNDLE/Contents/Info.plist"

echo "Ad-hoc signing $APP_BUNDLE..."
codesign --force --deep --sign - "$APP_BUNDLE"

if [[ "${1:-}" == "--install" ]]; then
    echo "Installing to $INSTALL_PATH..."
    pkill -x "$APP_NAME" 2>/dev/null || true
    rm -rf "$INSTALL_PATH"
    cp -R "$APP_BUNDLE" "$INSTALL_PATH"
    echo "Installed: $INSTALL_PATH"
else
    echo "Built: $APP_BUNDLE"
fi
