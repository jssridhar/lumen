<div align="center">

<img src="assets/logo.png" width="128" height="128" alt="DiskPulse logo" />

# DiskPulse

**Native macOS Desktop Widget, Menu Bar & Storage Intelligence — 100% local, zero telemetry, APFS-accurate.**

Stop guessing where your SSD went. Pinpoint the exact folders eating space, break down the opaque **"macOS & VM"** bucket, and jump straight into Finder or Terminal — without a single byte leaving your Mac.

[![macOS 14+](https://img.shields.io/badge/macOS-14%20Sonoma%2B-0A0E17?logo=apple&logoColor=white)](https://github.com/jssridhar/diskpulse/releases)
[![Apple Silicon](https://img.shields.io/badge/Apple%20Silicon-arm64-1D4ED8)](https://github.com/jssridhar/diskpulse/releases)
[![Zero Network](https://img.shields.io/badge/Privacy-100%25%20Offline%20%C2%B7%20Zero%20Network-10B981)](PRIVACY.md)
[![SwiftUI + WidgetKit](https://img.shields.io/badge/Built%20with-SwiftUI%20%2B%20WidgetKit-F97316)](CONTRIBUTING.md)
[![License: MIT](https://img.shields.io/badge/License-MIT-8B5CF6)](LICENSE)

<br />

<img src="assets/demo.gif" width="820" alt="DiskPulse animated showcase — Menu Bar, Dashboard, macOS & VM Breakdown, Quick Wins, and Desktop Widgets" />

<sub>Watch the <a href="https://github.com/jssridhar/diskpulse/releases/latest">full 1080p demo video</a> · Try instantly with <code>--demo</code> mode (synthetic data, zero disk reads)</sub>

</div>

---

## Why DiskPulse?

Most Mac storage apps either give you a vague *"System Data: 320 GB"* wall, choke on cloud-only Google Drive / iCloud stubs, or phone home with telemetry. DiskPulse was built to be fast, honest, and razor-sharp on modern macOS (including macOS 27 Liquid Glass).

| Feature | **DiskPulse** | macOS Storage Settings | DaisyDisk | GrandPerspective | CleanMyMac |
| --- | :---: | :---: | :---: | :---: | :---: |
| **Desktop Widgets (S / M / L)** | **Yes** | No | No | No | No |
| **Live Menu Bar Gauge + Popover** | **Yes** | No | No | No | Paid |
| **Smart Culprit Pinpointing** | **Yes** | No | Manual drill | Treemap only | Basic |
| **Differentiated `macOS & VM` Breakdown** | **Yes** | Opaque blob | Partial | No | Partial |
| **Skips `SF_DATALESS` Cloud Stubs** | **Yes** | Partial | Manual | No | Partial |
| **Finder + Safe Terminal Actions** | **Yes** | Limited | Reveal only | Reveal only | Auto-delete |
| **Try-Before-Access `--demo` Mode** | **Yes** | N/A | Trial | No | Trial |
| **100% Open Source & Zero Network** | **MIT** | Proprietary | Paid | GPL | Subscription |

---

## Key Features

- **Live Desktop Widgets (`Small`, `Medium`, `Large`)** — APFS capacity ring gauge, segmented category bar, free-space trend sparkline, delta pill (`+18.4 GB (1h)`), interactive refresh button, clickable Top Space Hogs, and reclaimable space strip. Configure each widget to **Smart Auto**, **Categories**, or **Top Space Hogs**.
- **High-Contrast Menu Bar Popover (Light & Dark)** — Engineered specifically so macOS 27 Liquid Glass never washes out muted gray text over dark IDE or Terminal windows. High-opacity adaptive surfaces, crisp `1px` borders, and WCAG AA/AAA semantic pill badges.
- **Concentration Culprit Pinpointing** — Drills automatically past generic wrappers (`Documents`, `Downloads`, `work`, `.cache`, `Application Support`) straight to the actual folder or archive cluster (e.g., `4K-Launch-Video › exports` or `studio-recordings-*.zip (9)`).
- **Differentiated `macOS & VM` Breakdown** — Click **macOS & VM** to see exactly what lives inside: *Sealed OS Volume*, *Preboot & Recovery*, *VM Swap & Sleepimage*, *Virtual Machines & App Containers* (Parallels, Steam, Chrome, FileProvider), *Apple Intelligence & System Assets*, and *Protected OS & Spotlight Data* — plus APFS purgeable & local snapshot counts.
- **Safe Terminal Integration (Zero Automation Prompts)** — Open any space hog directly in `Terminal.app`, run read-only `du` / `simctl` / `tmutil` inspections, or launch Quick Win commands through an explicit **confirmation sheet** that shows the exact command before running and automatically triggers a fresh scan afterward.
- **APFS & Cloud-Stub Accurate** — Sums real allocated blocks (`st_blocks * 512`), deduplicates hardlinks with a 64-shard striped inode set, and explicitly skips `SF_DATALESS` files, `~/Library/CloudStorage`, and `~/Library/Mobile Documents` so cloud-only files are never downloaded or miscounted.
- **Privacy-First Onboarding & `--demo` Mode** — Explore every feature immediately with 100% synthetic developer Mac data before granting any folder permissions. Full Disk Access is strictly optional and upgrades Trash/Mail/Safari measurement cleanly.

---

## Screenshots

### Desktop Widgets (Small, Medium & Large)
<p align="center">
  <img src="assets/screenshots/widgets-showcase.png" width="840" alt="DiskPulse Small, Medium, and Large macOS Desktop Widgets" />
</p>

### High-Contrast Menu Bar Popover — Dark & Light Mode
<p align="center">
  <img src="assets/screenshots/menubar-popover-dark.png" width="400" alt="DiskPulse Menu Bar Popover in Dark Mode" />
  &nbsp;&nbsp;
  <img src="assets/screenshots/menubar-popover-light.png" width="400" alt="DiskPulse Menu Bar Popover in Light Mode" />
</p>

### Dashboard Overview & Trend Sparkline
<p align="center">
  <img src="assets/screenshots/dashboard-overview.png" width="860" alt="DiskPulse Dashboard Overview" />
</p>

### Pinpointed Space Hogs (Expandable Children + Finder & Terminal)
<p align="center">
  <img src="assets/screenshots/dashboard-hogs.png" width="860" alt="DiskPulse Pinpointed Space Hogs" />
</p>

### Differentiated `macOS & VM` Breakdown
<p align="center">
  <img src="assets/screenshots/dashboard-system-breakdown.png" width="860" alt="DiskPulse macOS & VM Breakdown" />
</p>

### Reclaimable Quick Wins (Light Mode + Run in Terminal)
<p align="center">
  <img src="assets/screenshots/dashboard-reclaim.png" width="860" alt="DiskPulse Reclaimable Quick Wins" />
</p>

### Privacy-First Onboarding (Optional Full Disk Access + Demo Mode)
<p align="center">
  <img src="assets/screenshots/onboarding-access.png" width="540" alt="DiskPulse Onboarding Screen" />
</p>

---

## Install

### Option 1: Download Release (`.dmg`)
1. Grab **`DiskPulse-v1.0.0-arm64.dmg`** from [GitHub Releases](https://github.com/jssridhar/diskpulse/releases/latest).
2. Drag **DiskPulse.app** into **Applications**.
3. First launch (not yet Apple-notarized): **Right-click → Open → Open** once, or run:
   ```bash
   xattr -cr /Applications/DiskPulse.app
   ```

> **Security notice:** Only download official DiskPulse binaries from [GitHub Releases](https://github.com/jssridhar/diskpulse/releases) or build directly from source below. Beware of third-party mirrors.

### Option 2: Build from Source (No Xcode Project Needed)
Requires **macOS 14 Sonoma+** and Xcode Command Line Tools (`xcode-select --install`):

```bash
git clone https://github.com/jssridhar/diskpulse.git
cd diskpulse
./scripts/build.sh
open /Applications/DiskPulse.app
```

`scripts/build.sh` automatically detects any local `Apple Development` signing certificate (and extracts its Team ID to configure the shared App Group for WidgetKit), or cleanly falls back to ad-hoc signing (`-`). Pass `--no-install` to build into `build/DiskPulse.app` without touching `/Applications`.

### Try Demo Mode Safely
Want to preview the full UI before scanning a single file on your Mac?

```bash
open /Applications/DiskPulse.app --args --demo --no-onboarding
```

### Add Desktop Widgets
1. Right-click any empty spot on your macOS Desktop.
2. Choose **Edit Widgets…**.
3. Search for **DiskPulse** and drag **Small**, **Medium**, or **Large** onto your Desktop.
4. Right-click the placed widget → **Edit Widget** to switch between **Smart Auto**, **Categories**, or **Top Space Hogs**.

---

## Privacy & Verification

DiskPulse is built with zero compromises on privacy:

- **Zero network access** — neither the host app nor `DiskPulseWidget.appex` declares network entitlements or imports HTTP/analytics SDKs.
- **Read-only scanning** — only POSIX filesystem metadata (`fstatat`, `openat`, `st_blocks`, `SF_DATALESS`, modification time, inode count) is read. File contents are never opened.
- **Optional Full Disk Access** — works immediately in Standard Mode; Full Disk Access only unlocks `~/.Trash`, Mail, Safari, and Messages sizing.
- **Explicit Terminal confirmation** — DiskPulse never auto-deletes files or executes shell commands silently.

Audit it yourself in two seconds:

```bash
# 1. Confirm zero network calls anywhere in app, shared, or widget source
grep -rnE "URLSession|http://|https://" App/ Shared/ Widget/

# 2. Inspect actual signed entitlements on your installed bundle
codesign -d --entitlements :- /Applications/DiskPulse.app
codesign -d --entitlements :- /Applications/DiskPulse.app/Contents/PlugIns/DiskPulseWidget.appex
```

See [PRIVACY.md](PRIVACY.md) and [SECURITY.md](SECURITY.md) for full details.

---

## Architecture

```text
DiskPulse/
├── Shared/
│   ├── StorageModels.swift        # Codable APFS snapshot, categories, SystemBreakdownItem, ByteFmt
│   ├── SharedStore.swift          # Dynamic App Group I/O, history, delta math, Darwin notification bridge
│   └── DesignSystem.swift         # Stitch DESIGN.md WCAG AA/AAA dual-polarity tokens, DPBadge, DPAppGlyph
├── App/
│   ├── DiskScanner.swift          # Parallel openat/fstatat walker, simctl runtimes, macOS & VM breakdown
│   ├── DemoData.swift             # 100% synthetic 1 TB developer Mac dataset
│   ├── OnboardingView.swift       # 3-step privacy onboarding & live Full Disk Access check
│   ├── MenuBarPopoverView.swift   # Anti-washout Light/Dark popover with Finder & Terminal actions
│   ├── DashboardView.swift        # Overview, Pinpointed Space Hogs, SystemBreakdownCard, Quick Wins & Settings
│   └── DiskPulseApp.swift         # MenuBarExtra, Dashboard & Onboarding scenes, CLI flags, Terminal runner
├── Widget/
│   ├── DiskPulseTimelineProvider.swift
│   ├── DiskPulseWidgetViews.swift # Small, Medium & Large WidgetKit views
│   └── DiskPulseWidgetBundle.swift
├── Resources/                     # Templated Info.plist & entitlements (__BUNDLE_ID__, __APP_GROUP_ID__)
└── scripts/                       # build.sh, make_icon.swift, package_dmg.sh, render_showcase.sh, build_demo_video.sh
```

---

## Contributing & License

Contributions are welcome! Check [CONTRIBUTING.md](CONTRIBUTING.md) for guidelines (always test UI changes using `--demo` mode so no personal paths appear in commits or screenshots).

Released under the [MIT License](LICENSE).
