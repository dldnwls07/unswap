#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
ASSET_DIR="$REPO_ROOT/video/public/assets"

mkdir -p "$ASSET_DIR"
cp "$REPO_ROOT/App/AppIcon.icon/Assets/unswap-icon.png" "$ASSET_DIR/unswap-icon.png"
cp "$REPO_ROOT/docs/images/"*.png "$ASSET_DIR/"
cp "$REPO_ROOT/docs/images/app-icon.png" "$ASSET_DIR/app-icon-256.png"

echo "Synced assets into $ASSET_DIR"
