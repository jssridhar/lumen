# Privacy Policy

Lumen is built with a strict local-first, zero-telemetry architecture.

## What Lumen Collects
**Nothing.** Lumen does not collect, transmit, store remotely, or share any personal data, file names, folder paths, usage metrics, crash reports, or analytics.

## Network Access
- Lumen makes **one kind of network request**: when you click **Update Prices**, it downloads LiteLLM's public model price table from [raw.githubusercontent.com/BerriAI/litellm/main/model_prices_and_context_window.json](https://raw.githubusercontent.com/BerriAI/litellm/main/model_prices_and_context_window.json). Nothing about you or your usage is sent.
- There are no analytics SDKs, crash reporters or accounts. The WidgetKit extension has no network code.
- Disk scanning uses local filesystem metadata calls (`opendir`, `readdir`, `lstat`) and `diskutil apfs list -plist`.
## AI & System Pages
- To count tokens, Lumen reads the local logs written by Claude Code (`~/.claude*/projects`, Claude Cowork sessions), Codex (`~/.codex/sessions`), Antigravity (`~/.gemini/antigravity/conversations`), Kiro CLI (`~/.kiro/sessions/cli`), OpenCode (`~/.local/share/opencode/opencode.db`), and if installed Devin, Grok, Copilot CLI, Gemini CLI, Qwen Code, Cline, Roo Code, Kilo Code and Command Code (paths in the README). It keeps only timestamps, model names, project folder names and token counts. Prompts, code and responses are parsed in memory and never stored.
- Those numbers are stored in a local packed binary cache at `~/Library/Application Support/app.uselumen.lumen/ai-usage-cache.json` (no prompts, code or model responses are written).
- CPU, memory, swap and network throughput come from Mach host statistics and `sysctl`. Per-app CPU and memory come from `/bin/ps`, sampled only while a view that shows them is open.
- **Screen Time** records which app is in front every 15 seconds: the app's bundle ID and name, and seconds per day and per hour. No window titles, URLs, keystrokes or screenshots. It's stored in `~/Library/Application Support/app.uselumen.lumen/screen-time.json` for 30 days.

## On-Device Apple Intelligence (macOS 26+)
- Optional summaries, Q&A (`⌘K`), and cleanup explanations use Apple's `SystemLanguageModel.default` strictly on-device when macOS 26+ and Apple Intelligence are available. Lumen never uses Private Cloud Compute or external AI APIs.
- Short-lived sessions receive only pre-computed metrics calculated in Swift (totals, process memory, folder sizes and names, app durations). File contents, prompts, source code, window titles, and URLs are never sent to the model or saved.
- Every insight control stays hidden on Macs without Apple Intelligence and can be disabled in Settings.

## Cloud Files Stay Untouched
- Lumen explicitly skips `~/Library/CloudStorage`, `~/Library/Mobile Documents`, and any file flagged `SF_DATALESS` so cloud-only iCloud Drive, Google Drive, Dropbox, or OneDrive files are never downloaded or counted against local disk usage.

## Local Storage Only
- Snapshots (`snapshot.json`) and free-space trend history (`history.json`) are saved exclusively inside your Mac's App Group container (`~/Library/Group Containers/<AppGroupID>/`) so the Desktop Widget and Menu Bar app can share data offline.
- Running Lumen with `--dump-json <path>` writes a one-time snapshot to the path you explicitly specify.

## Read-Only by Design
- Lumen never automatically deletes, moves, or modifies your files.
- Cleanup actions either **Reveal in Finder**, **Copy Command**, or open your explicit confirmation dialog before launching macOS **Terminal.app** so you always inspect and control every command.

## Verify It Yourself
You can audit the entire codebase in seconds:
- Check for network code: `grep -rn "URLSession" App/ Shared/ Widget/` (only `AIPricing.update()` should appear)
- Check URLs in app source: `grep -rn "https://" App/ Shared/ Widget/` (only the LiteLLM price table URL and `https://uselumen.app` should appear)
- Inspect entitlements after build: `codesign -d --entitlements :- /Applications/Lumen.app`
