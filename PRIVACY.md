# Privacy Policy

DiskPulse is built with a strict local-first, zero-telemetry architecture.

## What DiskPulse Collects
**Nothing.** DiskPulse does not collect, transmit, store remotely, or share any personal data, file names, folder paths, usage metrics, crash reports, or analytics.

## Zero Network Access
- The DiskPulse host app and WidgetKit extension declare **zero network client entitlements** and contain **no `URLSession`, HTTP clients, or analytics SDKs**.
- All disk scanning uses local POSIX filesystem metadata calls (`opendir`, `readdir`, `lstat`) and `diskutil apfs list -plist`.
- The disk scanner **never reads file contents** — only file metadata (size in allocated blocks, extension, modification timestamp, inode/link count, and `SF_DATALESS` flags).

## AI & System Tab
- To count tokens, DiskPulse reads the local logs written by Claude Code (`~/.claude*/projects`, Claude Cowork sessions), Codex (`~/.codex/sessions`) and Antigravity (`~/.gemini/antigravity/conversations`). It keeps only timestamps, model names, project folder names and token counts. Prompts, code and responses are parsed in memory and never stored.
- Those numbers are cached in `~/Library/Application Support/DiskPulse/ai-usage-cache.json`.
- CPU, memory and swap come from Mach host statistics and `sysctl`. Per-app CPU and memory come from `/bin/ps`, sampled only while the AI & System tab is open.
- **Optional multi-Mac sync** is off by default. If you pick a sync folder, DiskPulse writes hourly token totals (model, project folder name, token counts) to `ai-usage-<Mac name>.json` in that folder. Whatever syncs that folder (Google Drive, iCloud Drive, Dropbox) moves the file; DiskPulse itself still makes no network requests.

## Cloud Files Stay Untouched
- DiskPulse explicitly skips `~/Library/CloudStorage`, `~/Library/Mobile Documents`, and any file flagged `SF_DATALESS` so cloud-only iCloud Drive, Google Drive, Dropbox, or OneDrive files are never downloaded or counted against local disk usage.

## Local Storage Only
- Snapshots (`snapshot.json`) and free-space trend history (`history.json`) are saved exclusively inside your Mac's App Group container (`~/Library/Group Containers/<AppGroupID>/`) so the Desktop Widget and Menu Bar app can share data offline.
- Running DiskPulse with `--dump-json <path>` writes a one-time snapshot to the path you explicitly specify.

## Read-Only by Design
- DiskPulse never automatically deletes, moves, or modifies your files.
- Cleanup actions either **Reveal in Finder**, **Copy Command**, or open your explicit confirmation dialog before launching macOS **Terminal.app** so you always inspect and control every command.

## Verify It Yourself
You can audit the entire codebase in seconds:
- Check for network code: `grep -rn "URLSession\|http://\|https://" App/ Shared/ Widget/`
- Inspect entitlements after build: `codesign -d --entitlements :- /Applications/DiskPulse.app`
