#!/usr/bin/env bash
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
BUILD_DIR="$PROJECT_DIR/build"
VERSION="${LUMEN_VERSION:-v1.1.0}"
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

cat > "$STAGE_DIR/INSTALL.txt" <<'EOF'
Lumen — AI usage, system and storage in your menu bar
=====================================================

1. Drag Lumen.app into the Applications folder.
2. First launch (if ad-hoc signed / not notarized):
   Right-click Lumen.app -> Open -> Open (one time only),
   or clear quarantine in Terminal:
     xattr -cr /Applications/Lumen.app
3. Try Demo Mode safely from the Welcome screen to explore with synthetic data,
   or click Get Started to scan your Mac 100% offline.
4. Add Desktop Widgets:
   Right-click your Desktop -> Edit Widgets... -> Search "Lumen".

Privacy: Zero network entitlements, zero telemetry, read-only by design.
Source & verification guide: https://github.com/jssridhar/lumen
EOF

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
