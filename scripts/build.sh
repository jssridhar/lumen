#!/usr/bin/env bash
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
BUILD_DIR="$PROJECT_DIR/build"
INSTALL=1
if [[ "${1:-}" == "--no-install" ]]; then
    INSTALL=0
fi

BUNDLE_ID="${LUMEN_BUNDLE_ID:-app.uselumen.lumen}"
SIGN_ID="${LUMEN_SIGN_ID:-}"

STAGED_APP="$BUILD_DIR/Lumen.app"
WIDGET_REL="Contents/PlugIns/LumenWidget.appex"
SDK_PATH="$(xcrun --show-sdk-path --sdk macosx)"
TARGET="arm64-apple-macos14.0"

echo "==> Preparing build dir..."
rm -rf "$BUILD_DIR"
mkdir -p "$BUILD_DIR"

echo "==> Generating AppIcon.icns and PNG brand assets..."
xcrun --sdk macosx swift "$PROJECT_DIR/scripts/make_icon.swift" "$BUILD_DIR/AppIcon.icns" --export-assets "$PROJECT_DIR/assets"

echo "==> Compiling Lumen host app..."
FM_FLAGS=()
if [[ -d "$SDK_PATH/System/Library/Frameworks/FoundationModels.framework" ]]; then
    FM_FLAGS=(-Xlinker -weak_framework -Xlinker FoundationModels)
fi
xcrun --sdk macosx swiftc \
    -target "$TARGET" \
    -sdk "$SDK_PATH" \
    -O \
    -parse-as-library \
    -framework SwiftUI \
    -framework AppKit \
    -framework Charts \
    -framework WidgetKit \
    -framework ServiceManagement \
    -framework IOKit \
    ${FM_FLAGS[@]+"${FM_FLAGS[@]}"} \
    -lsqlite3 \
    -o "$BUILD_DIR/Lumen" \
    "$PROJECT_DIR/Shared/StorageModels.swift" \
    "$PROJECT_DIR/Shared/SharedStore.swift" \
    "$PROJECT_DIR/Shared/DesignSystem.swift" \
    "$PROJECT_DIR/App/DemoData.swift" \
    "$PROJECT_DIR/App/DiskScanner.swift" \
    "$PROJECT_DIR/App/AIUsageScanner.swift" \
    "$PROJECT_DIR/App/AIToolReaders.swift" \
    "$PROJECT_DIR/App/AIPricing.swift" \
    "$PROJECT_DIR/App/SystemMonitor.swift" \
    "$PROJECT_DIR/App/LocalIntelligence.swift" \
    "$PROJECT_DIR/App/AIUsageView.swift" \
    "$PROJECT_DIR/App/ScreenTime.swift" \
    "$PROJECT_DIR/App/LocalIntelligenceViews.swift" \
    "$PROJECT_DIR/App/OnboardingView.swift" \
    "$PROJECT_DIR/App/MenuBarPopoverView.swift" \
    "$PROJECT_DIR/App/DashboardView.swift" \
    "$PROJECT_DIR/App/LumenApp.swift"

echo "==> Compiling LumenWidget extension..."
xcrun --sdk macosx swiftc \
    -target "$TARGET" \
    -sdk "$SDK_PATH" \
    -O \
    -parse-as-library \
    -application-extension \
    -framework WidgetKit \
    -framework SwiftUI \
    -framework AppIntents \
    -o "$BUILD_DIR/LumenWidget" \
    "$PROJECT_DIR/Shared/StorageModels.swift" \
    "$PROJECT_DIR/Shared/SharedStore.swift" \
    "$PROJECT_DIR/Shared/DesignSystem.swift" \
    "$PROJECT_DIR/Widget/LumenTimelineProvider.swift" \
    "$PROJECT_DIR/Widget/LumenWidgetViews.swift" \
    "$PROJECT_DIR/Widget/LumenWidgetBundle.swift"

SIGN_NAME=""
TEAM_ID=""
if [[ -z "$SIGN_ID" ]]; then
    SIGN_PROBE="$BUILD_DIR/.sign_probe"
    cp "$BUILD_DIR/Lumen" "$SIGN_PROBE"
    while IFS= read -r AUTO_LINE; do
        [[ -z "$AUTO_LINE" ]] && continue
        CAND_HASH="$(echo "$AUTO_LINE" | awk '{print $2}')"
        CAND_NAME="$(echo "$AUTO_LINE" | sed -E 's/.*"([^"]+)".*/\1/')"
        if codesign --force --sign "$CAND_HASH" --timestamp=none "$SIGN_PROBE" >/dev/null 2>&1 \
           && codesign --verify --strict "$SIGN_PROBE" >/dev/null 2>&1; then
            SIGN_ID="$CAND_HASH"
            SIGN_NAME="$CAND_NAME"
            break
        fi
        echo "==> Skipping unusable/revoked certificate: $CAND_NAME ($CAND_HASH)"
    done < <(security find-identity -v -p codesigning 2>/dev/null | grep "Apple Development:" || true)
    rm -f "$SIGN_PROBE"
fi

if [[ -n "$SIGN_ID" && "$SIGN_ID" != "-" ]]; then
    CERT_PEM="$(security find-certificate -c "${SIGN_NAME:-$SIGN_ID}" -p 2>/dev/null || true)"
    if [[ -n "$CERT_PEM" ]]; then
        TEAM_ID="$(echo "$CERT_PEM" | openssl x509 -noout -subject 2>/dev/null | sed -nE 's/.*OU *= *([A-Z0-9]+).*/\1/p' | head -n 1 || true)"
    fi
    if [[ -n "$TEAM_ID" ]]; then
        APP_GROUP_ID="${LUMEN_APP_GROUP_ID:-${TEAM_ID}.${BUNDLE_ID}}"
    else
        APP_GROUP_ID="${LUMEN_APP_GROUP_ID:-group.${BUNDLE_ID}}"
    fi
    echo "==> Signing with certificate (Team ID detected: ${TEAM_ID:-none})"
else
    SIGN_ID="-"
    APP_GROUP_ID="${LUMEN_APP_GROUP_ID:-group.${BUNDLE_ID}}"
    echo "==> No valid Apple Development certificate found — using ad-hoc signing"
fi

echo "==> Bundle ID: $BUNDLE_ID | App Group: $APP_GROUP_ID"

render_template() {
    local src="$1"
    local dst="$2"
    sed \
        -e "s|__BUNDLE_ID__|${BUNDLE_ID}|g" \
        -e "s|__APP_GROUP_ID__|${APP_GROUP_ID}|g" \
        "$src" > "$dst"
}

echo "==> Assembling $STAGED_APP..."
mkdir -p "$STAGED_APP/Contents/MacOS" "$STAGED_APP/Contents/Resources"
mkdir -p "$STAGED_APP/$WIDGET_REL/Contents/MacOS" "$STAGED_APP/$WIDGET_REL/Contents/Resources"

cp "$BUILD_DIR/Lumen" "$STAGED_APP/Contents/MacOS/Lumen"
cp "$BUILD_DIR/AppIcon.icns" "$STAGED_APP/Contents/Resources/AppIcon.icns"
cp "$PROJECT_DIR/Resources/model-prices.json" "$STAGED_APP/Contents/Resources/model-prices.json"
render_template "$PROJECT_DIR/Resources/App-Info.plist" "$STAGED_APP/Contents/Info.plist"
render_template "$PROJECT_DIR/Resources/App.entitlements" "$BUILD_DIR/App.entitlements"

cp "$BUILD_DIR/LumenWidget" "$STAGED_APP/$WIDGET_REL/Contents/MacOS/LumenWidget"
render_template "$PROJECT_DIR/Resources/Widget-Info.plist" "$STAGED_APP/$WIDGET_REL/Contents/Info.plist"
render_template "$PROJECT_DIR/Resources/Widget.entitlements" "$BUILD_DIR/Widget.entitlements"

echo "==> Signing inside-out..."
codesign --force --sign "$SIGN_ID" \
    --entitlements "$BUILD_DIR/Widget.entitlements" \
    --timestamp=none \
    "$STAGED_APP/$WIDGET_REL"

codesign --force --sign "$SIGN_ID" \
    --entitlements "$BUILD_DIR/App.entitlements" \
    --timestamp=none \
    "$STAGED_APP"

echo "==> Verifying signature..."
codesign --verify --deep --strict --verbose=2 "$STAGED_APP"

if [[ "$INSTALL" -eq 0 ]]; then
    echo "==> Build complete (--no-install): $STAGED_APP"
    exit 0
fi

APP_BUNDLE="/Applications/Lumen.app"
WIDGET_BUNDLE="$APP_BUNDLE/$WIDGET_REL"

echo "==> Stopping any running Lumen..."
pkill -f "/Applications/Lumen.app/Contents/MacOS/Lumen" || true
sleep 0.5

# Remove any legacy widget registration if present so Widget Gallery never shows duplicates
if [[ -d "$APP_BUNDLE/$WIDGET_REL" ]]; then
    LEGACY_ID="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$APP_BUNDLE/$WIDGET_REL/Contents/Info.plist" 2>/dev/null || true)"
    if [[ -n "$LEGACY_ID" && "$LEGACY_ID" != "${BUNDLE_ID}.widget" ]]; then
        echo "==> Unregistering previous widget ID: $LEGACY_ID"
        pluginkit -r "$APP_BUNDLE/$WIDGET_REL" 2>/dev/null || true
    fi
fi

echo "==> Installing to $APP_BUNDLE..."
rm -rf "$APP_BUNDLE"
ditto "$STAGED_APP" "$APP_BUNDLE"

echo "==> Registering app and WidgetKit extension..."
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$APP_BUNDLE"
pluginkit -a "$WIDGET_BUNDLE"
pluginkit -e use -i "${BUNDLE_ID}.widget"

echo "==> Done! Installed to $APP_BUNDLE"
