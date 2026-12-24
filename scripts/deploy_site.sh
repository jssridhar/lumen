#!/usr/bin/env bash
# Builds the DMG and deploys website/ to Cloudflare Pages (project "lumen", domain uselumen.app).
set -euo pipefail
PROJECT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
VERSION="${LUMEN_VERSION:-v1.1.0}"
"$PROJECT_DIR/scripts/package_dmg.sh"
mkdir -p "$PROJECT_DIR/website/download"
cp "$PROJECT_DIR/build/Lumen-${VERSION}-arm64.dmg" "$PROJECT_DIR/website/download/Lumen.dmg"
npx -y wrangler@latest pages project create lumen --production-branch main 2>/dev/null || true
npx -y wrangler@latest pages deploy "$PROJECT_DIR/website" --project-name lumen --branch main --commit-dirty=true
echo "If uselumen.app isn't attached yet: Cloudflare dashboard > Workers & Pages > lumen > Custom domains > add uselumen.app"
