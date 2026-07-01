#!/bin/zsh

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
SCRIPT="$ROOT_DIR/scripts/generate-app-icon.swift"
OUTPUT="$ROOT_DIR/Resources/AppIcon.icns"
ICONSET="$ROOT_DIR/Resources/AppIcon.iconset"
BIN="$ROOT_DIR/.build/generate-app-icon"

mkdir -p "$ROOT_DIR/.build" "$ROOT_DIR/Resources"

SWIFTC_ARGS=()
if [[ -n "${APPSWEEP_SDK:-}" ]]; then
    SWIFTC_ARGS+=(-sdk "$APPSWEEP_SDK")
elif [[ -n "${APP_UNINSTALLER_SDK:-}" ]]; then
    SWIFTC_ARGS+=(-sdk "$APP_UNINSTALLER_SDK")
fi

swiftc "${SWIFTC_ARGS[@]}" "$SCRIPT" -o "$BIN"
"$BIN" "$OUTPUT"
iconutil -c icns "$ICONSET" -o "$OUTPUT"
rm -rf "$ICONSET"

echo "Created: $OUTPUT"

