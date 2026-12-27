<div align="center">

<img src="assets/logo.png" width="112" height="112" alt="Lumen app icon" />

# Lumen

**See what your AI tools and your Mac are doing, from the menu bar.**

Tokens, estimated spend and speed for Claude Code, Codex, Antigravity, Devin, Grok, Copilot CLI, Gemini CLI, Cline and more, next to live CPU, memory, network, screen time and disk. Native Swift, about 40 MB of memory, everything read locally.

**[uselumen.app](https://uselumen.app)** · [Privacy](PRIVACY.md)

```bash
curl -fsSL https://uselumen.app/install.sh | bash
```

![macOS 14+](https://img.shields.io/badge/macOS-14%20Sonoma%2B-111?logo=apple&logoColor=white)
![Apple silicon](https://img.shields.io/badge/Apple%20silicon-arm64-111)
![Swift](https://img.shields.io/badge/SwiftUI-native-111)
[![License: MIT](https://img.shields.io/badge/License-MIT-111)](LICENSE)

<br />

<img src="assets/screenshots/dashboard-ai-usage-dark.png" width="820" alt="Lumen's AI Usage window" />

</div>

## Screenshots

| Menu bar | AI Usage |
|---|---|
| <img src="assets/screenshots/menubar-popover-light.png" width="400" alt="Menu bar panel"> | <img src="assets/screenshots/ai-usage-full-light.png" width="400" alt="AI Usage page"> |
| **System** | **Screen Time** |
| <img src="assets/screenshots/dashboard-system-light.png" width="400" alt="System page"> | <img src="assets/screenshots/dashboard-screen-time-light.png" width="400" alt="Screen Time page"> |
| **Storage** | **Quick Wins** |
| <img src="assets/screenshots/dashboard-overview.png" width="400" alt="Storage overview"> | <img src="assets/screenshots/dashboard-reclaim.png" width="400" alt="Quick Wins cleanup list"> |

<sub>Screenshots use synthetic demo data.</sub>

## How to use

1. **Install.** Run `curl -fsSL https://uselumen.app/install.sh | bash` in Terminal. It downloads Lumen, puts it in Applications and opens it ([see the script](https://uselumen.app/install.sh)).
2. **Or use the DMG.** Download [Lumen.dmg](https://uselumen.app/download/Lumen.dmg) and drag Lumen to Applications. The first time, run `xattr -dr com.apple.quarantine /Applications/Lumen.app` in Terminal, then open Lumen.
3. **Allow Full Disk Access** when the welcome screen asks. Click **Open System Settings**, switch Lumen on, and come back; Lumen notices by itself. You can skip this and turn it on later in Settings.
4. **Click the Lumen item in the menu bar** for today's AI spend, CPU, memory, disk, network and each AI tool. The menu bar label itself shows today's spend and free space.
5. **Click Open Lumen** for the full window:
   - **AI Usage**: spend for today, 7 and 30 days; a card per tool with tokens, speed and plan limits; charts; per-model and per-project tables.
   - **System**: live CPU, memory, network and swap, and apps ranked by memory.
   - **Screen Time**: time per app today and this week, and by hour. Right-click an app to ignore it.
   - **Storage, Space Hogs, Quick Wins**: where your disk space goes, the folders responsible, and cleanup commands you review before anything runs.
   - **Settings**: open at login, Full Disk Access, price updates and the Screen Time ignore list.

The first AI index of 30 days of logs takes about a minute. After that Lumen refreshes every 5 minutes in a couple of seconds.

## What it does

**AI usage**
- Tokens, estimated cost and calls for today, 7 days and 30 days, per tool, per model and per project.
- Speed in output tokens per second: last call, 24-hour and 7-day averages, and per model.
- Codex 5-hour and weekly limits with reset times.

| Tool | Where Lumen reads it | Notes |
|---|---|---|
| Claude Code (CLI, Desktop app's Code tab) | `~/.claude*/projects` | Each `CLAUDE_CONFIG_DIR` shows as its own source |
| Claude Cowork | `~/Library/Application Support/Claude*/local-agent-mode-sessions` | |
| Codex | `~/.codex/sessions`, `~/.codex/archived_sessions` | Includes plan limits |
| Antigravity | `~/.gemini/antigravity/conversations/*.db` | |
| Kiro CLI | `~/.kiro/sessions/cli` | Kiro reports credits, not tokens |
| OpenCode | `~/.local/share/opencode/opencode.db` | |
| Devin CLI & Desktop | `~/.local/share/devin/cli/sessions.db` | Includes measured speed per call |
| Grok Build CLI | `~/.grok/sessions/*/*/updates.jsonl` | Exact cost from Grok |
| GitHub Copilot CLI | `~/.copilot/session-store.db` | |
| Gemini CLI | `~/.gemini/tmp/*/chats/` | |
| Qwen Code | `~/.qwen/projects/*/chats/` | |
| Cline, Roo Code, Kilo Code | `globalStorage/<extension>/tasks/*/ui_messages.json` in VS Code, Cursor, Windsurf and others; `~/.local/share/kilo/kilo.db` | Cost reported by the extension |
| Command Code | `~/.commandcode/projects/*/*.jsonl` | Cost reported by the tool |

ChatGPT, claude.ai, Claude Desktop chat, Cursor and cloud-only web agents don't keep token counts on your Mac, so Lumen can't count them.

**Cost estimates** use public API list prices from [LiteLLM's price table](https://github.com/BerriAI/litellm/blob/main/model_prices_and_context_window.json), bundled in the app. They show what the same tokens would cost pay-as-you-go. Subscriptions cost less. Models without a public price are listed as unpriced instead of guessed.

**Screen Time**
- Time in each app today, this week and by hour, from the app in front sampled every 15 seconds.
- Video and calls count without typing (apps that keep the display awake); idle time, the lock screen and sleep don't.
- Ignore list for apps you don't want counted. Kept on your Mac for 30 days.

**System**
- CPU with load average, memory (app, wired, compressed, pressure), swap and uptime.
- Network download and upload speed, active interface and IP.
- Apps ranked by memory and CPU, with their icons.

**Storage**
- Free space and trend, and where space goes: media, dev tools and simulators, caches, downloads, apps, macOS and VM.
- Space Hogs pinpoints the folders responsible (simulator runtimes, `node_modules`, model weights).
- Quick Wins suggests cleanup commands that you review before anything runs. Lumen never deletes files on its own.
- Desktop widget for disk status.

**On-device insights (macOS 26+)**
- Auto-detects Apple Intelligence (`SystemLanguageModel.default`) on launch and when returning to the app; stays hidden on macOS 14/15 or when disabled.
- Menu bar brief and anomaly alerts, AI spend/cache/spike brief, live System **Diagnose**, disk-change and folder/Quick Wins safety notes with a goal cleanup planner, Screen Time standup recap, and `⌘K` Ask or Jump.
- Runs out-of-process on-device (never Private Cloud Compute), with numbers computed in Swift first. Turn it off anytime in Settings.

## Install

```bash
curl -fsSL https://uselumen.app/install.sh | bash
```

Or download [Lumen.dmg](https://uselumen.app/download/Lumen.dmg) (checksum at [Lumen.dmg.sha256](https://uselumen.app/download/Lumen.dmg.sha256)), drag Lumen to Applications, and the first time run:

```bash
xattr -dr com.apple.quarantine /Applications/Lumen.app
```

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
- System metrics sample every 3 seconds while a view is open and relax to every 12 seconds in the background.
- Freed memory is returned to macOS after each scan.

Typical footprint is around 40 MB.

## Privacy

Lumen has no account, telemetry or analytics. It reads files that your tools already write and stores only timestamps, model names, project folder names and token counts. The one network request is the optional **Update Prices** button, which downloads [LiteLLM's public price table](https://raw.githubusercontent.com/BerriAI/litellm/main/model_prices_and_context_window.json) from GitHub. See [PRIVACY.md](PRIVACY.md).

## Project layout

```
App/        Menu bar app: LumenApp, dashboard, AI usage scanner, pricing, system monitor, disk scanner
Shared/     Models, design system and storage shared with the widget
Widget/     WidgetKit extension
Resources/  Info.plists, entitlements, bundled model prices
Tests/      Standalone Swift accuracy tests (run automatically in CI)
scripts/    build.sh, package_dmg.sh, update_prices.py, screenshot renderers
packaging/  Homebrew cask template
website/    uselumen.app (static, Cloudflare Pages)
```

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md). Use `--demo` mode for screenshots so no personal paths end up in commits.

## License

MIT. See [LICENSE](LICENSE).
