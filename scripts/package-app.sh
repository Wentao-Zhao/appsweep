#!/bin/zsh

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_DIR="$ROOT_DIR/dist/AppSweep.app"
CONTENTS_DIR="$APP_DIR/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"

export CLANG_MODULE_CACHE_PATH="${CLANG_MODULE_CACHE_PATH:-$ROOT_DIR/.build/clang-module-cache}"
mkdir -p "$CLANG_MODULE_CACHE_PATH"

BUILD_ARGS=(--build-system native -c release)
if [[ "${APP_UNINSTALLER_SWIFTPM_DISABLE_SANDBOX:-0}" == "1" || "${APPSWEEP_SWIFTPM_DISABLE_SANDBOX:-0}" == "1" ]]; then
    BUILD_ARGS+=(--disable-sandbox)
fi
if [[ -n "${APP_UNINSTALLER_SDK:-}" ]]; then
    BUILD_ARGS+=(--sdk "$APP_UNINSTALLER_SDK")
elif [[ -n "${APPSWEEP_SDK:-}" ]]; then
    BUILD_ARGS+=(--sdk "$APPSWEEP_SDK")
fi

cd "$ROOT_DIR"
swift build "${BUILD_ARGS[@]}" --product AppUninstaller
BIN_DIR="$(swift build "${BUILD_ARGS[@]}" --show-bin-path)"

if [[ ! -f "$ROOT_DIR/Resources/AppIcon.icns" ]]; then
    "$ROOT_DIR/scripts/generate-app-icon.sh"
fi

rm -rf "$APP_DIR"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"

install -m 755 "$BIN_DIR/AppUninstaller" "$MACOS_DIR/AppUninstaller"
install -m 644 "$ROOT_DIR/Resources/Info.plist" "$CONTENTS_DIR/Info.plist"
install -m 644 "$ROOT_DIR/Resources/AppIcon.icns" "$RESOURCES_DIR/AppIcon.icns"

BUNDLE_ID="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$CONTENTS_DIR/Info.plist")"
SIGNING_IDENTITY="${APP_UNINSTALLER_SIGNING_IDENTITY:--}"

zsh "$ROOT_DIR/scripts/embed-sparkle.sh" "$APP_DIR" "$BIN_DIR" "$SIGNING_IDENTITY"
install -m 644 "$ROOT_DIR/Resources/Sparkle-LICENSE.txt" "$RESOURCES_DIR/Sparkle-LICENSE.txt"

if [[ "$SIGNING_IDENTITY" == "-" ]]; then
    codesign \
        --force \
        --sign - \
        --identifier "$BUNDLE_ID" \
        --requirements "=designated => identifier \"$BUNDLE_ID\"" \
        "$APP_DIR"
else
    codesign \
        --force \
        --sign "$SIGNING_IDENTITY" \
        --options runtime \
        --timestamp \
        "$APP_DIR"
fi

echo "Created: $APP_DIR"
