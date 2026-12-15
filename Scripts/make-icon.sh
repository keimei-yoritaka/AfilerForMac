#!/bin/bash
# Resources/AppIcon.svg から Resources/AppIcon.icns を作り直す。
#
# .icns は出来上がりを置いてあるので、アプリを組み立てるだけならこれを走らせる必要は無い。
# 絵を直したときだけ走らせる。rsvg-convert が要る（brew install librsvg）。
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SVG="$ROOT/Resources/AppIcon.svg"
ICNS="$ROOT/Resources/AppIcon.icns"

if ! command -v rsvg-convert >/dev/null; then
    echo "rsvg-convert がありません。brew install librsvg で入れてください" >&2
    exit 1
fi

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
SET="$WORK/AppIcon.iconset"
mkdir -p "$SET"

# iconutil が求める名前と大きさの組。@2x は倍の画素で同じ見た目になる
for pair in "16 icon_16x16" "32 icon_16x16@2x" \
            "32 icon_32x32" "64 icon_32x32@2x" \
            "128 icon_128x128" "256 icon_128x128@2x" \
            "256 icon_256x256" "512 icon_256x256@2x" \
            "512 icon_512x512" "1024 icon_512x512@2x"; do
    set -- $pair
    rsvg-convert -w "$1" -h "$1" "$SVG" -o "$SET/$2.png"
done

iconutil --convert icns "$SET" --output "$ICNS"
echo "$ICNS"
