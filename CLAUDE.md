# AfxMac — Claude 向けプロジェクトメモ

Windows の 2 画面ファイラ [あふw (AFXW)](https://fukushimalab.github.io/AFXW/) を
macOS 向けに作り直したもの。**公開ドキュメントのみを参照したクリーンルーム再実装**で、
オリジナルのコード・リソースは一切流用していない。

**Phase 0〜7 は完了済み。** 以降は機能追加・改善のフェーズ。

## まず読むもの

| ファイル | 中身 |
|---|---|
| [docs/PLAN.md](docs/PLAN.md) | 全体設計、各 Phase の成果と**判断の理由**、踏んだ落とし穴 |
| [docs/keymap.md](docs/keymap.md) | 既定キーマップ仕様 v2.6。**キーを触る前に必ず読む** |
| [README.md](README.md) | 使う側の説明 |
| [examples/](examples/README.md) | **既定の設定ファイル一式**。初回起動が作るものと同じ。生成物なので手で触らない |
| `docs/phase1〜7-checklist.md` | 各 Phase の動作確認手順。実機確認済み |
| [docs/dragdrop-checklist.md](docs/dragdrop-checklist.md) | ドラッグ & ドロップの動作確認手順 |
| [docs/mouse-checklist.md](docs/mouse-checklist.md) | ダブルクリック・右クリックメニューの動作確認手順 |
| [docs/info-path-checklist.md](docs/info-path-checklist.md) | 情報・パス（§3.10）の動作確認手順 |
| [docs/appearance-checklist.md](docs/appearance-checklist.md) | ライト / ダーク・一覧の背景の動作確認手順 |
| [docs/remaining-commands-checklist.md](docs/remaining-commands-checklist.md) | §3 の未実装だった 15 コマンドの動作確認手順 |
| [docs/ui-checklist.md](docs/ui-checklist.md) | ラベル行・パンくず・アイコンの動作確認手順 |
| [docs/clipboard-checklist.md](docs/clipboard-checklist.md) | クリップボード連携の動作確認手順 |
| [docs/menu-checklist.md](docs/menu-checklist.md) | メニュー（`J` など）の動作確認手順 |
| [docs/theme-checklist.md](docs/theme-checklist.md) | 配色の動作確認手順 |
| `Reference/*.png` | 見た目の参考にした Marta のスクリーンショット。**他社アプリの画面なのでリポジトリには入れていない**（手元にだけ置く） |

## 開発コマンド

```bash
swift build && swift test          # 385 テスト。全部通ること
./Scripts/build-app.sh             # build/AfxMac.app を組み立て（アドホック署名込み）
open build/AfxMac.app

./Scripts/dump-examples.sh         # examples/ を作り直す
./Scripts/make-icon.sh             # Resources/AppIcon.svg から .icns を作り直す
./Scripts/make-shots.sh            # README に載せる画面写真を撮り直す
```

**既定のキー割り当てや設定を変えたら `./Scripts/dump-examples.sh` を走らせる。**
忘れるとテストが落ちる（`ExampleFilesTests` が examples/ の陳腐化を検出する）。

**画面を目で確かめたいとき**（このリポジトリでは画面収録の許可が無く screenshot が撮れない）:

```bash
AFXMAC_SNAPSHOT=/tmp/afx.png ./build/AfxMac.app/Contents/MacOS/AfxMacApp
```

描画結果を PNG に書き出して終了する。**見た目の不具合はまずこれを撮って自分の目で見ること。**
フレームの数値から推測して対処を決めると、過去 2 回とも的外れな修正をした。

**開き始めるフォルダを変えたいとき**は `AFXMAC_START_DIR`（指定するとセッション復元を飛ばす）:

```bash
AFXMAC_START_DIR=/usr/bin AFXMAC_SNAPSHOT=/tmp/long.png ./build/AfxMac.app/Contents/MacOS/AfxMacApp
```

**別の設定で試したいとき**は `AFXMAC_SUPPORT_DIR` で置き場所を差し替える（自分の設定を汚さない）:

```bash
mkdir -p /tmp/afxconf && cp examples/*.conf examples/*.menu /tmp/afxconf/
sed -i '' 's/^appearance = .*/appearance = dark/' /tmp/afxconf/settings.conf
AFXMAC_SUPPORT_DIR=/tmp/afxconf AFXMAC_SNAPSHOT=/tmp/dark.png ./build/AfxMac.app/Contents/MacOS/AfxMacApp
```

**シートは本窓の描画結果に写らない。** `AFXMAC_SNAPSHOT_SHEET=settings`（設定画面）や
`=jump`（メニュー）`=theme`（配色）を足すとシートの側を撮る。項目を足したら必ず撮って、本当に出ているか目で見ること。

## モジュール構成

UI を持たない層はすべて単体テストできる。この分離は崩さない。

| モジュール | 責務 | 依存 |
|---|---|---|
| `AfxCore` | ファイル列挙・ソート・ペイン状態・検索・マスク・設定・プロセス起動 | なし |
| `AfxCommand` | CommandID / キーマップ / ディスパッチャ / 置換マクロ / 内部命令 / メニュー | AfxCore |
| `AfxFileOps` | コピー・移動・削除・一括リネーム・分割結合 | なし |
| `AfxArchive` | 書庫の一覧・展開・作成 | AfxCore |
| `AfxMacApp` | AppKit アプリ本体 | 上記すべて |

**キー入力は `キー → CommandID → 実行` の三段に分けてある。** この分離が、全キー再割り当て・
メニューファイル・マクロを同じ土台に乗せている。新しい操作を足すときは
`CommandID` を 1 つ増やし、`DefaultKeyMap` で割り当て、コントローラで実行を書く。

## 動かしてはいけない決定事項

理由は docs/PLAN.md と docs/keymap.md に書いてある。変えるならユーザに確認すること。

1. **`c-` = Command ⌘**（`s-`=Shift, `a-`=Option, `^-`=Control）。実機確認済みで確定
2. **US 配列が正準。** キー判定は仮想キーコード → US 刻印の表で行う。
   `charactersIgnoringModifiers` は Shift を反映するので使わない
3. **メインメニューにキーエクイバレントを持たせない。** ⌘ 空間はアプリが使う。
   `NSApp.windowsMenu` に登録すると AppKit が ⌘M を差し込むので、ウインドウメニューは置かない。
   **例外は編集メニュー**（`⌘A` `⌘C` `⌘V` `⌘X` `⌘Z`）。AppKit はこれらを
   メニュー経由でしか配らないため、無いと入力欄で貼り付けすらできない。
   **nil ターゲットにして**、一覧にフォーカスがあるときは自動的に無効になるようにしてある
4. **内蔵ビューアは作らない。** 中身の確認は QuickLook（`s-Enter`）と関連付けアプリに任せる
5. **対話的なコマンド実行（`X`）は作らない。** 実行の入り口はメニューファイルと keymap.conf だけ
6. **書庫の中は読み取り専用。** 移動・削除・リネーム・作成は明示的に断る
7. **配布・署名・公証・自動更新は不要**（自分用の実用ツールという方針）
8. **ツリー表示ジャンプ `a-T` は不採用**
9. **色は `Palette.color(.xxx)` 経由で引く**（`theme.conf` で 20 か所を変えられる）。
   **ダークの既定は Marta 由来の実測値、ライトは semantic color。**
   ライト側で semantic を崩すと明るさの切り替えが壊れる
10. **画面の明るさは macOS 本体と独立**（`appearance = system | light | dark`）。
   `NSApp.appearance` を差し替える。**色は必ず semantic color で描く** —
   固定色を 1 つ混ぜるとそこだけ切り替わらずに残る。
   1 行おきの縞（`rowStyle = striped`）も `alternatingContentBackgroundColors` に任せる
11. **マウスでできるのは ホイール / クリック / ダブルクリック / 右クリック / ドラッグ & ドロップ だけ。**
   キーボード主体という方針は変えない。**メニューの項目もキーと同じ CommandID を呼ぶだけ**で、
   実装を二重に持たない。
   ドロップの既定は**移動**、⌘ か ⌥ を押している間だけコピー（ユーザ判断で 2026-08-26 に反転）

## 実装上の約束

- **ファイルのコピーは `copyfile(3)` の `COPYFILE_ALL`。** `FileManager.copyItem` は使わない
  （拡張属性・リソースフォーク・ACL・quarantine を落とす）
- **リネームの入力欄で拡張子を選択から外す判定は `CopyName.stem(of:)`。**
  複製の `_copy` と同じ判定を使う（`deletingPathExtension` は `.gitconfig` を誤る）
- **同じ場所へのコピーは「複製」**（`report_copy.txt`）。`_copy` は**拡張子の手前**に入れる。
  先頭の `.` は拡張子の区切りではない（`.gitconfig` → `.gitconfig_copy`）。
  同じ場所への**移動**は断る（`validate` に `kind` を渡して分ける）
- **移動は同一ボリュームなら `rename(2)`。** またぐときだけコピー＋削除で、
  **1 つでも失敗したら元を消さない**
- **コピーは木を 1 ファイルずつに展開して運ぶ。** 進捗と中止のため
- **`FileCopier.copyFile` をフォルダに使わない。** `copyfile(3)` は空のディレクトリだけ作って
  成功を返す（`s-R` で踏んだ）。フォルダかもしれないものは `FileOperationRunner` に載せ、
  名前を変えるなら `FileOpRequest.rootName` で先頭だけ指定する
- **展開・取り出しは Phase 2 のコピー処理に載せる。** `tar` に直接書かせると黙って上書きする
- **ファイル名は NFC に正規化してから比較・ソートする**（macOS は NFD 混在）
- **一覧の列は空白パディングで揃えない。** 等幅フォントでも日本語グリフは ASCII の
  ちょうど 2 倍幅ではない。名前は実測して切り詰め、サイズ・日時は固定 x 座標に描く
- **桁の x 座標は `AfxCore/ListLayout` に一本化してある。** ラベル行（`PaneColumnHeaderView`）と
  一覧本体（`AfxListView`）が共有する。別々に計算するとラベルと値がずれる
- **領域の仕切りは `HairlineView`（`draw(_:)` で `separatorColor`）。**
  レイヤの背景色で塗らない — 明るさを切り替えても付いてこない
- **長いファイル名は中央省略**（`TextFit.truncateMiddle`）。拡張子は必ず残す
- **行き先の一覧は `places.conf` 1 つだけ**（`J` で行き、`;` で足す）。
  `bookmarks.conf` は廃止済みで、起動時に `places.conf` へ引っ越す
- **README の画面写真は `docs/images/`。** 撮り直しは `Scripts/make-shots.sh`。
  **個人のフォルダを写さない**（パス帯にパスが出る）。写すのは `/usr/share` と `/usr/bin`、
  設定も `examples/` を一時フォルダに展開したものを使う
- **アイコンの原本は `Resources/AppIcon.svg`。** `.icns` は出来上がりを置いてあるので、
  絵を直したときだけ `Scripts/make-icon.sh` を走らせる（`rsvg-convert` が要る）
- **スクロールバーは自前で描く。** `NSScroller` は `cacheDisplay` に写らず目で確かめられない。
  出ている間は右端に幅を空け、**ラベル行にも同じ幅を伝える**（`onGutterChange`）。
  寸法は `AfxCore/ScrollBar`（つまみは最短 24pt。潰れると掴めない）
- **ホイールはカーソルもフォーカスも動かさない**（眺めるための送り）。
  送った位置は `isFreeScrolled` で保ち、**カーソルが変わったときだけ**追従を再開する。
  トラックパッドの端数は `AfxCore/ScrollAccumulator` で持ち越す（捨てると進まない）
- **メニューの選択キーは行の位置**（上から `0`〜`9`、0 始まり、先頭 10 行だけ）。
  頭文字ではない。窓の大きさは中身から測る（`AfxMenu.preferredSize`）
- **メニューのカーソル移動も一覧と同じキー割り当て（`cursor.*`）を見る。**
  端での回り込みは `AfxCore/CursorMath` に一本化（負の剰余で毎回間違えるため）
- **フォルダを青で塗り分けない。** ダークで地に沈む。種別はアイコンと末尾の `/` で示す。
  どちらの窓がアクティブかは**パス帯の下地の色**で示す
- **ディスク上のサイズは論理サイズより小さくなることがある**（APFS のクローン・圧縮）。
  「必ずブロック単位に切り上がる」と思って比べない
- **クリップボードとドロップは同じ経路に載せる。** どちらも `FilePasteboard` で URL を取り、
  `DropPlanner` で選別してから `FileOperationRunner` に渡す
- **ドロップは `DropPlanner` で選別してから `FileOperationRunner` に渡す。**
  同じ場所・自分自身・自分の中に落としたものは失敗として数えず黙って外す。
  判定は `FileOperationRunner.validate` を使い回し、キーボード経由と結論をそろえる

## 過去に踏んだ落とし穴

同じ穴を二度掘らないこと。

- **`NSAppearance.currentDrawing()` を描画の外で信じない。** 意味を持つのは `draw(_:)` の
  最中だけで、外から呼ぶとアプリがダークでもライトを返すことがある。
  色を**プロパティに代入する**とき（`NSTextView.backgroundColor` など）は
  `window.effectiveAppearance.performAsCurrentDrawingAppearance { … }` で囲む
- **スナップショットを撮るときアプリを前面に出さない**（`AFXMAC_SNAPSHOT` があるときは
  `NSApp.activate` を呼ばない）。前に出すとターミナルで打っている文字が流れ込み、
  検索欄が開くなどして絵が汚れる
- **アイコンの影をグラデーションの上から `feDropShadow` でかけない。** 絵ごとぼかすと
  暗い地に横縞が出る。同じ形の黒い板を後ろに 1 枚置き、**そちらだけ**をぼかす
- **`.icns` を差し替えても Dock や Finder は古い絵を出し続けることがある**（アイコンの覚え書き）。
  `touch build/AfxMac.app` で更新される
- **スナップショットの PNG はディスプレイのプロファイルで保存される。**
  色を画素で検証するときは絶対値で比べず、**同じ画像の中の既知の色と突き合わせる**
- **再現実験のときはビルドの成否を必ず見る。** 一時フックがコンパイルエラーのまま
  古いバイナリが動き、「再現しない」と誤判定しかけた
- **巻き取り領域に `NSTextView` を敷くときは寸法の設定を省かない**（`minSize` `maxSize`
  `isVerticallyResizable` `autoresizingMask` `textContainer`）。無いと**幅が 0 のまま**で
  文字が 1 つも流し込まれない。窓を画面に出すと直るので、**スナップショットでだけ空**になり
  長く気づけなかった（メッセージ窓で踏んだ）
- **背景を塗らないビューを作らない。** ライトのときは白地に白で気づけず、
  ダークにした途端そこだけ白い帯として残る（`PaneView` のステータス行で踏んだ）
- **反転ビュー（`isFlipped`）に `NSImage` を描くときは `respectFlipped: true` を付ける。**
  付けないと絵が上下逆さまになる（一覧のアイコンで踏んだ）
- **行ごとに `NSWorkspace.icon(forFile:)` を呼ばない。** 種別（拡張子）で引いて使い回す
  （`FileIconCache`）。描画のたびに数十回走って重くなる
- **`draw(_:)` で `dirtyRect.fill()` してはいけない。** bounds より大きい矩形が渡され、
  兄弟ビューの上まで塗り潰す。必ず `bounds.intersection(dirtyRect)`
- **ルートのレイアウトに縦向き `NSStackView` を使わない。** alignment 既定の `.centerX` が
  サブビューを中央へ寄せ、`.width` にしてもスタック幅までは広げない
- **`ditto --keepParent` はディレクトリなら自分の名前、ファイルなら親ディレクトリ名を足す。**
  意味が違うので分岐が要る
- **モデルを書き換えたら `pane.refresh()` を呼ぶ。** 一覧だけ更新されてステータス行が
  古いまま、という取りこぼしを 2 回やった
- **既定キーマップの二重割り当て**は assert で検出する仕掛けが入っている（`DefaultKeyMap.make`）
- **`NSDragOperation` の ⌘ は `.move` ではなく `.generic`。** ドラッグ元が許すマスクに
  `.generic` を入れておかないと、⌘ を押した瞬間にドロップ不可になる
- **`.generic` が立っているだけでは ⌘ とは限らない。** 修飾キー無しのときは相手の集合が
  そのまま来る。`.move` が一緒に立っていないことまで見て初めて ⌘ と判る
- **`mouseDown` でドラッグを始めない。** 4pt 以上動いてから。
  そうしないとカーソルを合わせるつもりのクリックがドラッグになる

## 変更時にやること

- **キーを足す／変えるときは docs/keymap.md も更新する。** 版番号を上げ、変更点の表に追記する
- `keymap.conf` は初回起動時に `KeyMapWriter` が `DefaultKeyMap` から生成する。
  **書き出し → 読み戻しが元と一致する**ことをテストで固定してあるので、手で書き写さない
- **`examples/` も同じ理由で手で書かない。** `Scripts/dump-examples.sh` が
  初回起動と同じ経路（`KeymapTemplate` + `AppStores`）を通して生成する
- **既定値を変えても、利用者の設定ファイルは書き換わらない**（初回起動時にしか書かないため）。
  `keymap.conf` と `places.conf` で 2 度当たった。既定を変えたら
  「古いファイルが残っている環境ではどう見えるか」まで確かめ、直し方を伝えること
- **`CommandID` の raw value は利用者の `keymap.conf` に書かれる名前。**
  変えるときは `CommandID.aliases` に古い名前を足して読めるようにする
- **設計判断はコードのコメントではなく docs/PLAN.md に残す**（「なぜそうしたか」が
  次のセッションに伝わるように）
- ユーザへのキー案内は **記号だけで済ませず「Command + Shift + F」と言葉で併記する**

## まだ無いもの

| 項目 | 状況 |
|---|---|
| Finder のコンテキストメニューの**完全**再現 | **不可**（Finder が自前で組み立てており取り出す API が無い）。右クリック / `-` では**同じ並びを AfxMac の操作で組み直している**。「共有」だけはシステム提供のものをそのまま載せるので中身は一致 |
| 書庫へのファイル追加 | 未対応。展開→追加→再圧縮が要る |
| 性能検証（10 万エントリ） | 未実施 |
| アクセシビリティ | 一覧を自前描画にした代償で非対応 |
| バージョン管理 | git / GitHub（`AfilerForMac`、public、MIT） |
