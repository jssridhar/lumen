#!/bin/bash
# Lumen installer: downloads the latest Lumen.dmg, copies Lumen.app to /Applications and opens it.
# Usage: curl -fsSL https://uselumen.app/install.sh | bash
set -euo pipefail

URL="${LUMEN_DMG_URL:-https://uselumen.app/download/Lumen.dmg}"
APP="/Applications/Lumen.app"

if [[ "$(uname -s)" != "Darwin" ]]; then echo "Lumen runs on macOS only."; exit 1; fi
if [[ "$(uname -m)" != "arm64" ]]; then echo "Lumen needs a Mac with Apple silicon."; exit 1; fi
major="$(sw_vers -productVersion | cut -d. -f1)"
if (( major < 14 )); then echo "Lumen needs macOS 14 Sonoma or later."; exit 1; fi

tmp="$(mktemp -d)"
mnt=""
cleanup() {
  [[ -n "$mnt" ]] && hdiutil detach "$mnt" -quiet >/dev/null 2>&1 || true
  rm -rf "$tmp"
}
trap cleanup EXIT

echo "Downloading Lumen…"
curl -fsSL "$URL" -o "$tmp/Lumen.dmg"

mnt="$(hdiutil attach "$tmp/Lumen.dmg" -nobrowse -readonly -mountrandom "$tmp" | awk -F'\t' '/\/Volumes|\/private|\/var|\/tmp/ {print $NF}' | tail -1)"
[[ -d "$mnt/Lumen.app" ]] || { echo "Couldn't read the download. Try again."; exit 1; }

if pgrep -xq Lumen; then osascript -e 'quit app "Lumen"' >/dev/null 2>&1 || true; sleep 1; fi

echo "Installing to /Applications…"
if [[ -w /Applications ]]; then
  rm -rf "$APP" && ditto "$mnt/Lumen.app" "$APP"
else
  sudo rm -rf "$APP" && sudo ditto "$mnt/Lumen.app" "$APP"
fi
xattr -dr com.apple.quarantine "$APP" 2>/dev/null || true

open "$APP"
echo "Done. Lumen is in your menu bar."
