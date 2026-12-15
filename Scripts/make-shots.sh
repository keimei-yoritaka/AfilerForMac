#!/bin/bash
# README に載せる画面写真（docs/images/*.png）を撮り直す。
#
# 画面収録の許可が要らない AFXMAC_SNAPSHOT を使うので、CI でも走る。
# **自分の設定は使わない。** examples/ の既定を一時フォルダに展開し、
# そこに置いた sessions.json で左右の窓を決める（個人のフォルダを写さないため）。
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="$ROOT/docs/images"
APP="$ROOT/build/AfxMac.app/Contents/MacOS/AfxMacApp"

# 写すフォルダ。更新日時や持ち主が人によって変わらない場所を選ぶ
LEFT="${AFX_SHOT_LEFT:-/usr/share}"
RIGHT="${AFX_SHOT_RIGHT:-/usr/bin}"

[ -x "$APP" ] || "$ROOT/Scripts/build-app.sh" >/dev/null

CONF="$(mktemp -d)"
trap 'rm -rf "$CONF"' EXIT
cp "$ROOT"/examples/*.conf "$ROOT"/examples/*.menu "$CONF"/
mkdir -p "$OUT"

# 左右に別のフォルダを出すために、終了時の状態を自分で書いておく
python3 - "$CONF" "$LEFT" "$RIGHT" <<'PY'
import json, sys, datetime
conf, left, right = sys.argv[1:4]
def pane(path, cursor):
    return {"path": path, "cursorName": cursor, "sortKey": "name", "sortAscending": True,
            "directoriesFirst": True, "columns": 1, "fontSize": 13.0,
            "showHidden": False, "maskPatterns": []}
json.dump({"slots": {}, "last": {
    "left": pane(left, "doc"), "right": pane(right, "swift"), "activeSide": 0,
    "savedAt": datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
}}, open(conf + "/sessions.json", "w"))
PY

shot() {   # shot <出力名> <シート名(空なら本窓)>
    AFXMAC_SUPPORT_DIR="$CONF" AFXMAC_SNAPSHOT="$OUT/$1" \
        AFXMAC_SNAPSHOT_SHEET="$2" "$APP" >/dev/null 2>&1
    echo "$OUT/$1"
}

set_conf() { sed -i '' "s/^$1 = .*/$1 = $2/" "$CONF/settings.conf"; }

set_conf appearance dark
shot main-dark.png ""
shot settings.png settings
shot favorites.png jump
shot theme.png theme

set_conf appearance light
shot main-light.png ""
