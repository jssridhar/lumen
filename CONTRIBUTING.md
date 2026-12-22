# Contributing to DiskPulse

Thanks for helping make DiskPulse faster, clearer, and even smarter for macOS!

## Development Setup
- **Requirements:** macOS 14 Sonoma or later, Xcode Command Line Tools (`xcode-select --install`), Apple Silicon (`arm64`) recommended.
- **No external dependencies:** DiskPulse is pure SwiftUI, AppKit, Charts, AppIntents, and WidgetKit — no CocoaPods, SPM downloads, or Electron.

### Build & Run Locally
```bash
./scripts/build.sh
open /Applications/DiskPulse.app
```

### Build Without Installing (CI / Quick Check)
```bash
./scripts/build.sh --no-install
```

### Demo Mode (Synthetic Data)
Always test UI changes and capture screenshots using synthetic demo data so real file paths never enter commits or screenshots:
```bash
open /Applications/DiskPulse.app --args --demo --no-onboarding
```

### Build Showcase Screenshots & Demo Video
```bash
./scripts/render_showcase.sh
```

## Guidelines
1. Keep **zero network code, zero telemetry, and zero third-party SDKs**.
2. Never commit personal identifiers, signing Team IDs, emails, real local paths, or real screenshots showing personal filenames.
3. Preserve **zero-error, zero-warning** compilation under `scripts/build.sh`.
4. Ensure high contrast in **both Light and Dark mode** by using `DPColors` and `AdaptiveTone` from `Shared/DesignSystem.swift`.
5. Keep `DiskScanner` strictly **read-only** and safe around `SF_DATALESS` cloud stubs.

## Submitting Pull Requests
- Fork the repository and create a focused branch (`feat/...` or `fix/...`).
- Verify `./scripts/build.sh --no-install` exits `0` with no warnings.
- Include Light & Dark mode screenshots (from `--demo` mode) for any UI change.
