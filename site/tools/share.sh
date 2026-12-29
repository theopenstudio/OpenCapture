#!/bin/sh
# Takes img/share-logo.jpg again from tools/share.html. Needs a Chrome, and sips (part of macOS).
set -e
cd "$(dirname "$0")/.."
chrome="${CHROME:-/Applications/Google Chrome.app/Contents/MacOS/Google Chrome}"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
"$chrome" --headless --hide-scrollbars --window-size=1200,630 --virtual-time-budget=3000 \
  --user-data-dir="$tmp/profile" --screenshot="$tmp/share.png" "file://$PWD/tools/share.html" 2>/dev/null
sips -s format jpeg -s formatOptions 88 "$tmp/share.png" --out img/share-logo.jpg >/dev/null
