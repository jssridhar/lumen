# Security Policy

## Official Distribution
Only download prebuilt Lumen binaries from:
- **Official site:** `https://uselumen.app` (`curl -fsSL https://uselumen.app/install.sh | bash` or `https://uselumen.app/download/Lumen.dmg`)
- **GitHub Releases:** `https://github.com/jssridhar/lumen/releases`
- **Homebrew tap:** `brew install --cask jssridhar/tap/lumen` (once the public tap is published)
- Or build directly from source using `./scripts/build.sh`.

Verify downloaded DMGs with SHA-256 (`shasum -a 256 -c Lumen.dmg.sha256` or the `.sha256` file attached to each GitHub Release). Beware of third-party mirrors claiming to distribute Lumen.

## Security Model
- **Single optional network call:** Lumen has no accounts, analytics or telemetry. The only outbound request is when you click **Update Prices**, which downloads LiteLLM's public JSON price list from `raw.githubusercontent.com`. The WidgetKit extension has no network code.
- **Sandboxed widget:** `LumenWidget.appex` runs inside the macOS App Sandbox (`com.apple.security.app-sandbox = true`) with read access solely to the shared App Group container and volume capacity APIs.
- **Read-only scanning:** Lumen only inspects filesystem metadata (`lstat`) and never writes to scanned directories or deletes files automatically. Protected folders (Desktop, Documents, Downloads, Pictures, Movies, Music, Trash, Mail, Safari, Messages, cloud mounts) are skipped until Full Disk Access is granted.
- **Explicit Terminal confirmation:** Cleanup commands are never executed silently. Lumen shows the exact command in a confirmation sheet and only opens `Terminal.app` after you confirm.

## Reporting a Vulnerability
Please report security issues privately via **GitHub Security Advisories** (`https://github.com/jssridhar/lumen/security/advisories/new`) or open a minimal issue without sharing sensitive personal filesystem paths. We aim to respond within 48 hours.
