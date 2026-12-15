#!/bin/bash
# examples/ に既定の設定ファイル一式を書き出す。
#
# 中身は初回起動が作るものと**一字一句同じ**（同じ経路を通している）。
# 既定のキー割り当てや設定を変えたら、これを走らせて examples/ を更新すること。
# 更新を忘れると `swift test` が落ちる（ExampleFilesTests）。
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

swift build --product AfxMacApp
BIN="$(swift build --product AfxMacApp --show-bin-path)/AfxMacApp"

AFXMAC_DUMP_DEFAULTS="$ROOT/examples" "$BIN"
echo "examples/ を更新しました"
