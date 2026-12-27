#!/usr/bin/env bash
set -euo pipefail

if [[ $# -lt 1 ]]; then
  echo "Usage: ./release.sh <version> [release_notes]"
  echo "Example: ./release.sh 1.0.1 \"Sửa lỗi nhỏ và tối ưu giao diện\""
  exit 1
fi

VERSION="$1"
NOTES="${2:-Phiên bản GODA Calendar v$VERSION}"
GITHUB_REPO="${GITHUB_REPO:-phannhatgoda/GODA-Calendar}"
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"

cd "$SCRIPT_DIR"
BUILD_NUMBER="$(date +%Y%m%d%H)"
VERSION="$VERSION" BUILD_NUMBER="$BUILD_NUMBER" GITHUB_REPO="$GITHUB_REPO" ./build.sh --universal --dist

ZIP_PATH="$SCRIPT_DIR/dist/GODA-Calendar-$VERSION.zip"
DMG_PATH="$SCRIPT_DIR/dist/GODA-Calendar-$VERSION.dmg"

echo "==> Publishing GitHub Release v$VERSION to $GITHUB_REPO..."
gh release create "v$VERSION" "$ZIP_PATH" "$DMG_PATH" \
  --repo "$GITHUB_REPO" \
  --title "GODA Calendar v$VERSION" \
  --notes "$NOTES"

echo "==> Done! Users can update in 1 click or download from:"
echo "https://github.com/$GITHUB_REPO/releases/tag/v$VERSION"
