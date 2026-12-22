# Security Policy

## Official Distribution
Only download prebuilt DiskPulse binaries from:
- **GitHub Releases:** `https://github.com/jssridhar/diskpulse/releases`
- Or build directly from source using `./scripts/build.sh`.

Beware of third-party mirror sites or unofficial downloads claiming to be DiskPulse.

## Security Model
- **Zero network access:** Neither the app nor its WidgetKit extension makes outbound network connections.
- **Sandboxed widget:** `DiskPulseWidget.appex` runs inside the macOS App Sandbox (`com.apple.security.app-sandbox = true`) with read access solely to the shared App Group container and volume capacity APIs.
- **Read-only scanning:** DiskPulse only inspects filesystem metadata (`lstat`) and never writes to scanned directories or deletes files automatically.
- **Explicit Terminal confirmation:** Cleanup commands are never executed silently — DiskPulse shows the exact command inside a confirmation modal and only launches macOS `Terminal.app` after explicit user confirmation.

## Reporting a Vulnerability
Please report security issues privately via **GitHub Security Advisories** (`https://github.com/jssridhar/diskpulse/security/advisories/new`) or open a minimal issue without sharing sensitive personal filesystem paths. We aim to respond within 48 hours.
