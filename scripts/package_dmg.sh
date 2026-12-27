#!/usr/bin/env bash
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
BUILD_DIR="$PROJECT_DIR/build"
VERSION="${LUMEN_VERSION:-v1.2.0}"
DMG_NAME="Lumen-${VERSION}-arm64.dmg"
DMG_PATH="$BUILD_DIR/$DMG_NAME"
STAGE_DIR="$BUILD_DIR/dmg-stage"
MOUNT_POINT=""

cleanup() {
    if [[ -n "$MOUNT_POINT" ]]; then
        hdiutil detach "$MOUNT_POINT" -quiet >/dev/null 2>&1 || true
    fi
    rm -rf "$STAGE_DIR"
}
trap cleanup EXIT

echo "==> Building Lumen.app (--no-install)..."
chmod +x "$PROJECT_DIR/scripts/build.sh"
"$PROJECT_DIR/scripts/build.sh" --no-install

echo "==> Staging DMG contents..."
rm -rf "$STAGE_DIR" "$DMG_PATH" "${DMG_PATH}.sha256"
mkdir -p "$STAGE_DIR"
ditto "$BUILD_DIR/Lumen.app" "$STAGE_DIR/Lumen.app"
ln -s /Applications "$STAGE_DIR/Applications"


echo "==> Creating $DMG_PATH..."
hdiutil create \
    -volname "Lumen" \
    -srcfolder "$STAGE_DIR" \
    -ov \
    -format UDZO \
    "$DMG_PATH"

echo "==> Verifying DMG mounts cleanly..."
MOUNT_POINT="$(mktemp -d /tmp/lumen-dmg.XXXXXX)"
hdiutil attach "$DMG_PATH" -nobrowse -readonly -mountpoint "$MOUNT_POINT" >/dev/null
test -d "$MOUNT_POINT/Lumen.app"
test -L "$MOUNT_POINT/Applications"
codesign --verify --deep --strict "$MOUNT_POINT/Lumen.app"
hdiutil detach "$MOUNT_POINT" -quiet
rmdir "$MOUNT_POINT"
MOUNT_POINT=""

(cd "$BUILD_DIR" && shasum -a 256 "$DMG_NAME" > "${DMG_NAME}.sha256")
echo "==> DMG verified: $DMG_PATH"
cat "${DMG_PATH}.sha256"
