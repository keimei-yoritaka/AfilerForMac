#!/bin/bash
# AfxMac.app を組み立てる。
# SwiftPM は .app バンドルを作らないので、実行ファイルを Contents/MacOS に置いて
# Info.plist を添える。アドホック署名まで行うので、そのまま起動できる。
set -euo pipefail

CONFIG="${1:-debug}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP="$ROOT/build/AfxMac.app"

cd "$ROOT"
swift build -c "$CONFIG" --product AfxMacApp
BIN="$(swift build -c "$CONFIG" --product AfxMacApp --show-bin-path)/AfxMacApp"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/AfxMacApp"
cp "$ROOT/Resources/Info.plist" "$APP/Contents/Info.plist"
cp "$ROOT/Resources/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
printf 'APPL????' > "$APP/Contents/PkgInfo"

# アドホック署名。TCC(フルディスクアクセス)は署名 ID 単位で記憶されるため、
# 署名しておかないと再ビルドのたびに許可し直しになる。
codesign --force --sign - --identifier local.afxmac "$APP" >/dev/null 2>&1 \
    || echo "警告: 署名に失敗しました（起動はできます）"

echo "$APP"
