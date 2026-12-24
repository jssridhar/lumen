<div align="center">

<img src="assets/logo.png" width="112" height="112" alt="Lumen app icon" />

# Lumen

**See what your AI tools and your Mac are doing, from the menu bar.**

Tokens, estimated spend and speed for Claude Code, Codex, Antigravity, Kiro and OpenCode, next to live CPU, memory, network and disk. Native Swift, about 40 MB of memory, everything read locally.

[Website](https://uselumen.app) · [Download](https://uselumen.app/download/Lumen.dmg) · [Privacy](PRIVACY.md)

![macOS 14+](https://img.shields.io/badge/macOS-14%20Sonoma%2B-111?logo=apple&logoColor=white)
![Apple silicon](https://img.shields.io/badge/Apple%20silicon-arm64-111)
![Swift](https://img.shields.io/badge/SwiftUI-native-111)
[![License: MIT](https://img.shields.io/badge/License-MIT-111)](LICENSE)

</div>

## What it does

**AI usage**
- Tokens, estimated cost and calls for today, 7 days and 30 days, per tool, per model and per project.
- Speed in output tokens per second: last call, 24-hour and 7-day averages, and per model.
- Codex 5-hour and weekly limits with reset times.
- Optional multi-Mac totals through a folder you already sync (Google Drive, iCloud Drive, Dropbox). Each Mac shares hourly totals only.

| Tool | Where Lumen reads it | Notes |
|---|---|---|
| Claude Code (CLI, Desktop app's Code tab) | `~/.claude*/projects` | Each `CLAUDE_CONFIG_DIR` shows as its own source |
| Claude Cowork | `~/Library/Application Support/Claude*/local-agent-mode-sessions` | |
| Codex | `~/.codex/sessions`, `~/.codex/archived_sessions` | Includes plan limits |
| Antigravity | `~/.gemini/antigravity/conversations/*.db` | |
| Kiro CLI | `~/.kiro/sessions/cli` | Kiro reports credits, not tokens |
| OpenCode | `~/.local/share/opencode/opencode.db` | |

ChatGPT, claude.ai, Claude Desktop chat, Cursor, Devin and other cloud-run agents don't keep token counts on your Mac, so Lumen can't count them.

**Cost estimates** use public API list prices from [LiteLLM's price table](https://github.com/BerriAI/litellm/blob/main/model_prices_and_context_window.json), bundled in the app. They show what the same tokens would cost pay-as-you-go. Subscriptions cost less. Models without a public price are listed as unpriced instead of guessed.

**System**
- CPU with load average, memory (app, wired, compressed, pressure), swap and uptime.
- Network download and upload speed, active interface and IP.
- Apps ranked by memory and CPU, with AI apps highlighted.

**Storage**
- Free space and trend, and where space goes: media, dev tools and simulators, caches, downloads, apps, macOS and VM.
- Space Hogs pinpoints the folders responsible (simulator runtimes, `node_modules`, model weights).
- Quick Wins suggests cleanup commands that you review before anything runs. Lumen never deletes files on its own.
- Desktop widget for disk status.

## Install

Download [Lumen.dmg](https://uselumen.app/download/Lumen.dmg) and drag Lumen to Applications.

> **Lumen is in preview and not yet notarized by Apple.** After moving it to Applications, right-click (or Control-click) Lumen and choose **Open**, then click **Open** in the dialog. You only need to do this once. You can also use System Settings → Privacy & Security → **Open Anyway**.

Requires macOS 14 Sonoma or later on Apple silicon.

### Build from source

No Xcode project needed, only the Command Line Tools:

```bash
./scripts/build.sh              # builds and installs to /Applications/Lumen.app
./scripts/build.sh --no-install # builds into build/Lumen.app
./scripts/package_dmg.sh        # builds a DMG in build/
```

`build.sh` signs with your Apple Development certificate if you have one (needed for the widget's App Group) and falls back to ad-hoc signing. Set `LUMEN_SIGN_ID=-` to force ad-hoc.

To refresh the bundled price table: `python3 scripts/update_prices.py`.

Run `open /Applications/Lumen.app --args --demo --no-onboarding` to explore with synthetic disk data.

## Performance

Lumen indexes the last 30 days of logs once (about a minute for several GB of transcripts), then refreshes every 5 minutes in about 2 seconds:
- Usage events are stored as packed 88-byte records in a binary cache, loaded with a single copy.
- Claude transcripts only grow, so Lumen parses only the bytes added since the last pass.
- Lines that aren't model calls are skipped with a byte search instead of a JSON parse.
- Freed memory is returned to macOS after each scan.

Typical footprint is around 40 MB.

## Privacy

Lumen has no account, telemetry or analytics. It reads files that your tools already write and stores only timestamps, model names, project folder names and token counts. The one network request is the optional **Update Prices** button. See [PRIVACY.md](PRIVACY.md).

## Project layout

```
App/        Menu bar app: LumenApp, dashboard, AI usage scanner, pricing, system monitor, disk scanner
Shared/     Models, design system and storage shared with the widget
Widget/     WidgetKit extension
Resources/  Info.plists, entitlements, bundled model prices
scripts/    build.sh, package_dmg.sh, update_prices.py, screenshot renderers
website/    uselumen.app (static, Cloudflare Pages)
```

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md). Use `--demo` mode for screenshots so no personal paths end up in commits.

## License

MIT. See [LICENSE](LICENSE).
