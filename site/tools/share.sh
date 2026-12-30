#!/bin/sh
# Takes img/share.jpg from tools/share.html and ../Resources/Brand/social-preview.png from tools/social.html.
# Needs a Chrome, and sips (part of macOS).
set -e
cd "$(dirname "$0")/.."
chrome="${CHROME:-/Applications/Google Chrome.app/Contents/MacOS/Google Chrome}"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
take() { # name, size
  "$chrome" --headless --hide-scrollbars --window-size="$2" --virtual-time-budget=3000 --allow-file-access-from-files \
    --user-data-dir="$tmp/profile" --screenshot="$tmp/$1.png" "file://$PWD/tools/$1.html" 2>/dev/null
}
take share 1200,630
sips -s format jpeg -s formatOptions 88 "$tmp/share.png" --out img/share.jpg >/dev/null
take social 1280,640
cp "$tmp/social.png" ../Resources/Brand/social-preview.png
