#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")" && pwd)"
APP_NAME="Volume Scroll"
BUILD_DIR="$ROOT_DIR/build"
APP_BUNDLE="$BUILD_DIR/$APP_NAME.app"
INSTALL_PATH="/Applications/$APP_NAME.app"

INSTALL=false
UNIVERSAL=false

for arg in "$@"; do
    case "$arg" in
        --install) INSTALL=true ;;
        --universal) UNIVERSAL=true ;;
        *)
            echo "Unknown option: $arg" >&2
            echo "Usage: $0 [--install] [--universal]" >&2
            exit 1
            ;;
    esac
done

rm -rf "$BUILD_DIR"
mkdir -p "$APP_BUNDLE/Contents/MacOS" "$APP_BUNDLE/Contents/Resources"

compile_arch() {
    local arch="$1"
    local out="$2"
    echo "Compiling $APP_NAME ($arch)..."
    swiftc \
        -O \
        -parse-as-library \
        -module-cache-path "$BUILD_DIR/module-cache" \
        -target "${arch}-apple-macosx13.0" \
        -framework Cocoa \
        -framework CoreAudio \
        -framework AudioToolbox \
        -framework ApplicationServices \
        -framework ServiceManagement \
        "$ROOT_DIR"/Sources/*.swift \
        -o "$out"
}

if [[ "$UNIVERSAL" == true ]]; then
    compile_arch "arm64" "$BUILD_DIR/${APP_NAME}-arm64"
    compile_arch "x86_64" "$BUILD_DIR/${APP_NAME}-x86_64"
    echo "Creating universal binary..."
    lipo -create \
        "$BUILD_DIR/${APP_NAME}-arm64" \
        "$BUILD_DIR/${APP_NAME}-x86_64" \
        -output "$APP_BUNDLE/Contents/MacOS/$APP_NAME"
    rm -f "$BUILD_DIR/${APP_NAME}-arm64" "$BUILD_DIR/${APP_NAME}-x86_64"
else
    compile_arch "$(uname -m)" "$APP_BUNDLE/Contents/MacOS/$APP_NAME"
fi

cp "$ROOT_DIR/Info.plist" "$APP_BUNDLE/Contents/Info.plist"

echo "Ad-hoc signing $APP_BUNDLE..."
codesign --force --deep --sign - "$APP_BUNDLE"

if [[ "$INSTALL" == true ]]; then
    echo "Installing to $INSTALL_PATH..."
    pkill -x "$APP_NAME" 2>/dev/null || true
    rm -rf "$INSTALL_PATH"
    cp -R "$APP_BUNDLE" "$INSTALL_PATH"
    echo "Installed: $INSTALL_PATH"
else
    echo "Built: $APP_BUNDLE"
fi
