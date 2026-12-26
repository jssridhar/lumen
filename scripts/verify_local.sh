#!/usr/bin/env bash
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
SDK_PATH="$(xcrun --show-sdk-path --sdk macosx)"
ARCH="$(uname -m)"
TARGET="${ARCH}-apple-macos14.0"
OS_VER="$(sw_vers -productVersion)"
TMP_DIR="$(mktemp -d "${TMPDIR:-/tmp}/lumen-verify.XXXXXX")"
trap 'rm -rf "$TMP_DIR"' EXIT

FM_FLAGS=()
HAS_FM_SDK=0
if [[ -d "$SDK_PATH/System/Library/Frameworks/FoundationModels.framework" ]]; then
    FM_FLAGS=(-Xlinker -weak_framework -Xlinker FoundationModels)
    HAS_FM_SDK=1
fi

CLEAN_INSTALL=0
for arg in "$@"; do
    case "$arg" in
        --clean) CLEAN_INSTALL=1 ;;
        *)
            echo "Unknown option: $arg (usage: $0 [--clean])"
            exit 1
            ;;
    esac
done

echo "==> Lumen Local Verification"
echo "    macOS: $OS_VER ($ARCH)"
echo "    SDK:   $SDK_PATH"
if [[ "$HAS_FM_SDK" -eq 1 ]]; then
    echo "    FoundationModels in SDK: YES (will weak-link)"
else
    echo "    FoundationModels in SDK: NO (features auto-hidden)"
fi
echo ""

if [[ "$CLEAN_INSTALL" -eq 1 ]]; then
    echo "==> [0/5] Removing previous Lumen install and app data (--clean)..."
    pkill -x Lumen 2>/dev/null || true
    pkill -f "/Applications/Lumen.app/Contents/MacOS/Lumen" 2>/dev/null || true
    sleep 0.5
    if [[ -d "/Applications/Lumen.app/Contents/PlugIns/LumenWidget.appex" ]]; then
        pluginkit -r "/Applications/Lumen.app/Contents/PlugIns/LumenWidget.appex" 2>/dev/null || true
    fi
    rm -rf "/Applications/Lumen.app"
    rm -rf "$HOME/Library/Application Support/app.uselumen.lumen"
    rm -rf "$HOME/Library/Caches/app.uselumen.lumen"
    rm -f "$HOME/Library/Preferences/app.uselumen.lumen.plist"
    defaults delete app.uselumen.lumen 2>/dev/null || true
    shopt -s nullglob
    for item in "$HOME/Library/Containers/app.uselumen.lumen"* "$HOME/Library/Group Containers/"*"app.uselumen.lumen"*; do
        rm -rf "$item/Data/Library/Application Support" "$item/Data/Library/Caches" "$item/Data/Library/Preferences" 2>/dev/null || true
        rm -rf "$item" 2>/dev/null || true
    done
    shopt -u nullglob
    echo "    Removed old app, widget registration, caches, preferences, and containers."
    echo "    AI tool logs (~/.claude, ~/.codex, etc.) were NOT touched and will re-index on launch."
    echo ""
fi

echo "==> [1/5] Running Swift accuracy & gating unit tests..."
xcrun --sdk macosx swiftc \
    -target "$TARGET" \
    -sdk "$SDK_PATH" \
    -parse-as-library \
    -framework SwiftUI \
    -framework AppKit \
    -framework Charts \
    -framework IOKit \
    ${FM_FLAGS[@]+"${FM_FLAGS[@]}"} \
    -lsqlite3 \
    -o "$TMP_DIR/LumenAccuracyTests" \
    "$PROJECT_DIR/Shared/StorageModels.swift" \
    "$PROJECT_DIR/Shared/SharedStore.swift" \
    "$PROJECT_DIR/Shared/DesignSystem.swift" \
    "$PROJECT_DIR/App/AIPricing.swift" \
    "$PROJECT_DIR/App/AIUsageScanner.swift" \
    "$PROJECT_DIR/App/AIToolReaders.swift" \
    "$PROJECT_DIR/App/ScreenTime.swift" \
    "$PROJECT_DIR/App/DiskScanner.swift" \
    "$PROJECT_DIR/App/SystemMonitor.swift" \
    "$PROJECT_DIR/App/LocalIntelligence.swift" \
    "$PROJECT_DIR/Tests/LumenAccuracyTests.swift"
"$TMP_DIR/LumenAccuracyTests"
echo ""

echo "==> [2/5] Running live on-device FoundationModels smoke test..."
cat > "$TMP_DIR/fm_smoke.swift" <<'EOF'
import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

@main
struct Smoke {
    static func main() async {
        #if canImport(FoundationModels)
        if #available(macOS 26.0, *) {
            switch SystemLanguageModel.default.availability {
            case .available:
                print("    Status: available")
                let start = Date()
                do {
                    let session = LanguageModelSession(
                        instructions: "Reply in one plain sentence using only the given numbers."
                    )
                    let opts = GenerationOptions(temperature: 0.2, maximumResponseTokens: 60)
                    let resp = try await session.respond(
                        to: "CPU 18%, RAM 12/32 GB, AI spend $4.20 today, 180 GB free.",
                        options: opts
                    )
                    let ms = Int(Date().timeIntervalSince(start) * 1000)
                    print("    Inference OK (\(ms) ms): \(resp.content.trimmingCharacters(in: .whitespacesAndNewlines))")
                } catch {
                    print("    Inference error: \(error)")
                    exit(1)
                }
            case .unavailable(let reason):
                print("    Status: unavailable (\(reason)) — Lumen will auto-hide on-device features.")
            @unknown default:
                print("    Status: unavailable (unknown) — Lumen will auto-hide on-device features.")
            }
            return
        }
        #endif
        print("    Status: unsupported OS/SDK — Lumen will auto-hide on-device features.")
    }
}
EOF
xcrun --sdk macosx swiftc \
    -target "$TARGET" \
    -sdk "$SDK_PATH" \
    -parse-as-library \
    ${FM_FLAGS[@]+"${FM_FLAGS[@]}"} \
    -o "$TMP_DIR/fm_smoke" \
    "$TMP_DIR/fm_smoke.swift"
"$TMP_DIR/fm_smoke"
echo ""

echo "==> [3/5] Building and installing /Applications/Lumen.app..."
"$PROJECT_DIR/scripts/build.sh"
echo ""

echo "==> [4/5] Verifying code signature and FoundationModels weak-linking..."
codesign --verify --deep --strict /Applications/Lumen.app
if [[ "$HAS_FM_SDK" -eq 1 ]]; then
    if otool -l /Applications/Lumen.app/Contents/MacOS/Lumen | grep -A 3 "LC_LOAD_WEAK_DYLIB" | grep -q "FoundationModels"; then
        echo "    OK: FoundationModels linked via LC_LOAD_WEAK_DYLIB"
    elif otool -L /Applications/Lumen.app/Contents/MacOS/Lumen | grep -q "FoundationModels"; then
        echo "FAIL: FoundationModels is strongly linked instead of LC_LOAD_WEAK_DYLIB."
        exit 1
    else
        echo "FAIL: FoundationModels was in the SDK but missing from Lumen binary."
        exit 1
    fi
else
    echo "    OK: Built without FoundationModels SDK (gracefully hidden mode)"
fi
echo ""

echo "==> [5/5] Launching Lumen and checking memory..."
open /Applications/Lumen.app
sleep 3
PID="$(pgrep -x Lumen | head -n 1 || true)"
if [[ -z "$PID" ]]; then
    echo "FAIL: Lumen did not stay running after launch."
    exit 1
fi
MEM="$(ps -o rss= -p "$PID" | awk '{printf "%.1f MB", $1/1024}')"
echo "    Running (PID $PID) · RSS: $MEM"
echo ""
echo "========================================================="
echo "  PASS: Lumen is built, verified, and running."
echo "  Try: Open Lumen and press Cmd+K, or toggle Apple"
echo "  Intelligence in System Settings to verify auto-hide."
echo "========================================================="
