#!/usr/bin/env bash
# Builds the DMG and deploys website/ to Cloudflare Pages (project "uselumen", domain uselumen.app).
set -euo pipefail
PROJECT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
VERSION="${LUMEN_VERSION:-v1.1.0}"
"$PROJECT_DIR/scripts/package_dmg.sh"
mkdir -p "$PROJECT_DIR/website/download"
cp "$PROJECT_DIR/build/Lumen-${VERSION}-arm64.dmg" "$PROJECT_DIR/website/download/Lumen.dmg"
cp "$PROJECT_DIR/build/Lumen-${VERSION}-arm64.dmg.sha256" "$PROJECT_DIR/website/download/Lumen.dmg.sha256"
npx -y wrangler@latest pages deploy "$PROJECT_DIR/website" --project-name uselumen --branch main --commit-dirty=true
