# Contributing to Lumen

Thanks for helping make Lumen faster and more accurate on macOS.

## Development Setup
- **Requirements:** macOS 14 Sonoma or later, Xcode Command Line Tools (`xcode-select --install`), Apple silicon (`arm64`) recommended.
- **No external dependencies:** Pure SwiftUI, AppKit, Charts, AppIntents, WidgetKit and SQLite3.

### Build & Run Locally
```bash
./scripts/build.sh
open /Applications/Lumen.app
```

### Build Without Installing
```bash
./scripts/build.sh --no-install
```

### Run Accuracy Tests
```bash
mkdir -p build
SDK_PATH="$(xcrun --show-sdk-path --sdk macosx)"
xcrun --sdk macosx swiftc -target arm64-apple-macos14.0 -sdk "$SDK_PATH" \
  -parse-as-library -framework SwiftUI -framework AppKit -framework Charts -framework IOKit -lsqlite3 \
  -o build/LumenAccuracyTests \
  Shared/StorageModels.swift Shared/SharedStore.swift Shared/DesignSystem.swift \
  App/AIPricing.swift App/AIUsageScanner.swift App/AIToolReaders.swift \
  App/ScreenTime.swift App/DiskScanner.swift App/SystemMonitor.swift \
  Tests/LumenAccuracyTests.swift
./build/LumenAccuracyTests
```

### Demo Mode (Synthetic Data)
Test UI changes and capture screenshots using synthetic demo data so real paths never enter commits or screenshots:
```bash
open /Applications/Lumen.app --args --demo --no-onboarding
```

### Build Showcase Screenshots
```bash
./scripts/render_showcase.sh
```

## Guidelines
1. Keep **zero telemetry and zero third-party SDKs**. The only allowed outbound network call is the optional LiteLLM price-table update in `App/AIPricing.swift` (enforced by CI).
2. Never commit personal identifiers, signing Team IDs, `.wrangler/` cache files, emails, real local paths, or real screenshots showing personal filenames.
3. Preserve **zero-error, zero-warning** compilation under `scripts/build.sh`.
4. Add unit tests in `Tests/LumenAccuracyTests.swift` whenever you change a parser, cost calculation, or timestamp rule.
5. Ensure high contrast in **both Light and Dark mode** by using `DPColors` and `AdaptiveTone` from `Shared/DesignSystem.swift`.
6. Keep `DiskScanner` strictly **read-only**, guarded against privacy prompts without Full Disk Access, and safe around `SF_DATALESS` cloud stubs.

## Submitting Pull Requests
- Fork the repository and create a focused branch (`feat/...` or `fix/...`).
- Run the accuracy tests and verify `./scripts/build.sh --no-install` exits `0` with no warnings.
- Include Light & Dark mode screenshots (from `--demo` mode) for any UI change.
