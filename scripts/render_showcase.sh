#!/usr/bin/env bash
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
OUT_DIR="$PROJECT_DIR/build/showcase"
SDK_PATH="$(xcrun --show-sdk-path --sdk macosx)"
TARGET="arm64-apple-macos14.0"

mkdir -p "$OUT_DIR"

echo "==> Compiling app showcase renderer..."
FM_FLAGS=()
if [[ -d "$SDK_PATH/System/Library/Frameworks/FoundationModels.framework" ]]; then
    FM_FLAGS=(-Xlinker -weak_framework -Xlinker FoundationModels)
fi
xcrun --sdk macosx swiftc \
    -target "$TARGET" \
    -sdk "$SDK_PATH" \
    -parse-as-library \
    -framework SwiftUI \
    -framework AppKit \
    -framework Charts \
    ${FM_FLAGS[@]+"${FM_FLAGS[@]}"} \
    -lsqlite3 \
    -o "$OUT_DIR/render_app_showcase" \
    "$PROJECT_DIR/Shared/StorageModels.swift" \
    "$PROJECT_DIR/Shared/SharedStore.swift" \
    "$PROJECT_DIR/Shared/DesignSystem.swift" \
    "$PROJECT_DIR/App/DemoData.swift" \
    "$PROJECT_DIR/App/AIUsageScanner.swift" \
    "$PROJECT_DIR/App/AIToolReaders.swift" \
    "$PROJECT_DIR/App/AIPricing.swift" \
    "$PROJECT_DIR/App/SystemMonitor.swift" \
    "$PROJECT_DIR/App/LocalIntelligence.swift" \
    "$PROJECT_DIR/App/AIUsageView.swift" \
    "$PROJECT_DIR/App/ScreenTime.swift" \
    "$PROJECT_DIR/App/LocalIntelligenceViews.swift" \
    "$PROJECT_DIR/scripts/DemoAI.swift" \
    "$PROJECT_DIR/App/OnboardingView.swift" \
    "$PROJECT_DIR/App/MenuBarPopoverView.swift" \
    "$PROJECT_DIR/App/DashboardView.swift" \
    "$PROJECT_DIR/scripts/render_app_showcase.swift"

echo "==> Preparing showcase widget views (read-only copy)..."
sed \
    -e 's/^private struct SmallLumenView/struct SmallLumenView/' \
    -e 's/^private struct MediumLumenView/struct MediumLumenView/' \
    -e 's/^private struct LargeLumenView/struct LargeLumenView/' \
    "$PROJECT_DIR/Widget/LumenWidgetViews.swift" > "$OUT_DIR/LumenWidgetViews.swift"

echo "==> Compiling widget showcase renderer..."
xcrun --sdk macosx swiftc \
    -target "$TARGET" \
    -sdk "$SDK_PATH" \
    -parse-as-library \
    -framework SwiftUI \
    -framework AppKit \
    -framework WidgetKit \
    -framework AppIntents \
    -o "$OUT_DIR/render_widget_showcase" \
    "$PROJECT_DIR/Shared/StorageModels.swift" \
    "$PROJECT_DIR/Shared/SharedStore.swift" \
    "$PROJECT_DIR/Shared/DesignSystem.swift" \
    "$PROJECT_DIR/App/DemoData.swift" \
    "$OUT_DIR/LumenWidgetViews.swift" \
    "$PROJECT_DIR/scripts/render_widget_showcase.swift"

echo "==> Rendering screenshots from 100% synthetic DemoData..."
"$OUT_DIR/render_app_showcase" "$PROJECT_DIR/assets"
"$OUT_DIR/render_widget_showcase" "$PROJECT_DIR/assets"
echo "==> Done rendering showcase assets!"
