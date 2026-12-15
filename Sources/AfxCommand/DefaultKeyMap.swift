import Foundation

/// Phase 1 の既定キーマップ。docs/keymap.md v2（US 配列 / `c-` = Command ⌘）に対応する。
///
/// Phase 2 以降のコマンドはまだ CommandID が無いため、ここには現れない。
public enum DefaultKeyMap {
    public static func make() -> KeyMap {
        var map = KeyMap()
        // 同じキーを二度割り当てると後勝ちで黙って消える。既定表では事故なので気づけるようにする。
        var used = Set<String>()

        func bind(_ token: String, _ id: CommandID) {
            guard let chord = try? KeyChord.parse(token) else {
                assertionFailure("既定キーマップの記述が不正: \(token)")
                return
            }
            if !used.insert(chord.token).inserted {
                assertionFailure("既定キーマップでキーが重複: \(chord.token) → \(id.rawValue)")
            }
            map.bind(chord, to: .command(id), in: .filer)
        }
        func bindPrefix(_ token: String, _ name: String) {
            guard let chord = try? KeyChord.parse(token) else { return }
            map.bind(chord, to: .prefix(name), in: .filer)
        }
        func bindUnder(_ prefix: String, _ token: String, _ id: CommandID) {
            guard let chord = try? KeyChord.parse(token) else { return }
            map.bind(chord, to: .command(id), in: .filer, under: prefix)
        }

        // §3.1 カーソル移動・ディレクトリ移動
        bind("Up", .cursorUp)
        bind("Down", .cursorDown)
        bind("a-Up", .cursorPageUp)
        bind("a-Down", .cursorPageDown)
        bind("c-Up", .cursorTop)
        bind("c-Down", .cursorBottom)
        // fn+矢印 が発行する物理キーも受理しておく（押せる環境では使えた方がよい）
        bind("PgUp", .cursorPageUp)
        bind("PgDn", .cursorPageDown)
        bind("Home", .cursorTop)
        bind("End", .cursorBottom)

        bind("Enter", .execDefault)
        bind("s-Enter", .execAlternate)
        bind("c-Enter", .execAssociated)
        bind("BS", .navParent)
        bind("s-BS", .navExitVirtual)
        // 矢印の向きと窓の位置を一致させる。端の窓では何も起きない。
        bind("Right", .paneMoveRight)
        bind("Left", .paneMoveLeft)
        bind("a-Right", .historyForward)
        bind("a-Left", .historyBack)
        bind("Tab", .paneSwitch)
        bind("Esc", .modeCancel)
        bind("q", .appQuit)
        bind("s-q", .appQuitWithoutSave)
        bind("a-z", .appNewWindow)

        // §3.2 ジャンプ
        bind("j", .jumpRegistered)
        bind("s-j", .jumpInput)
        bind("c-s-j", .jumpInputOpposite)
        bind("a-j", .jumpMenuOpposite)
        bind("g", .jumpDesktop)
        bind("s-g", .jumpDownloads)
        bind("c-s-g", .jumpDocuments)
        bind("a-g", .jumpMenuOpposite)
        bind("l", .jumpVolume)
        bind("s-l", .webSearch)
        bind("h", .jumpHistory)
        bind(";", .favoriteToggle)
        bind("a-b", .favoriteToggle)
        bind("\\", .jumpRoot)
        // 頭文字ジャンプ。⌘ ではなく Control 空間にまとめて置く（docs §6.2）
        map.bindAlphanumerics(modifiers: [.control], to: .command(.jumpFirstChar), in: .filer)

        // §3.7 検索・§3.4 絞り込み
        bind("f", .findIncremental)
        bind("s-f", .findSubtree)
        bind("c-s-f", .findGrep)
        bind("s-;", .maskMenu)
        bind("a-;", .maskInput)
        // US 配列では `*` が `s-8` になり、状態復帰（`s-4`〜`s-9`）と正面衝突する。
        // 空いている ` / ~ に移した（docs/keymap.md §6.1）。
        bind("`", .markWildcardMenu)
        bind("s-`", .markWildcardInput)

        // §3.4 マーク・選択
        bind("Space", .markToggleDown)
        bind("s-Space", .markToggleUp)
        bind("a", .markInvertFiles)
        bind("s-a", .markInvertAll)
        bind("a-a", .markClearAll)

        // §3.3 逆窓同期
        bind("o", .syncPushToOpposite)
        bind("s-o", .syncPullFromOpposite)

        // §3.5 ファイル操作
        bind("k", .dirMake)
        bind("s-k", .moveToNewDir)
        bind("c", .copyToOpposite)
        // Finder の ⌘D と同じ。同じフォルダの中で複製する
        bind("c-d", .copyDuplicate)
        bind("s-c", .copyToRegistered)
        bind("a-c", .copyToHistory)
        bind("c-a-c", .copyToChosen)
        bind("m", .moveToOpposite)
        bind("s-m", .moveToRegistered)
        bind("a-m", .moveToHistory)
        bind("c-a-m", .moveToChosen)
        bind("t", .copyToCursorDir)
        bind("s-t", .copyToParent)
        bind("c-s-t", .copyToChosenSingle)
        bind("y", .moveToCursorDir)
        bind("s-y", .moveToParent)
        bind("c-s-y", .moveToChosenSingle)
        bind("d", .deleteTrash)
        bind("s-d", .deletePermanent)
        bind("a-d", .trashOpen)
        bind("r", .rename)
        bind("s-r", .renameCopy)
        bind("c-s-r", .renameBatch)

        // §3.8 圧縮・展開
        bind("p", .packToOpposite)
        bind("s-p", .packIndividual)
        bind("c-s-p", .packToSelf)
        bind("a-p", .packWithMethod)
        bind("u", .unpackToOpposite)
        bind("s-u", .unpackToSelf)
        bind("c-s-u", .unpackFlat)

        // §3.10 情報・パス
        bind("i", .sizeOnDisk)
        bind("s-i", .sizeLogical)
        bind("c-s-i", .infoInspector)
        bind("n", .pathCopyFull)
        bind("s-n", .pathCopyDir)
        bind("c-s-n", .pathCopyName)
        // 本体キーが `-` なので、修飾子の切り出しに食われないことを KeyChord 側で担保している
        bind("a--", .pathCopyMenu)

        // §3.11 比較・小物
        bind("w", .compareMarkDiff)
        bind("s-w", .toolsSplitJoin)

        // §3.6 ソート（S を前置キーとする 2 ストローク）
        bindPrefix("s", "sort")
        bindUnder("sort", "s", .sortSize)
        bindUnder("sort", "e", .sortExt)
        bindUnder("sort", "t", .sortTime)
        bindUnder("sort", "f", .sortName)
        bindUnder("sort", "a", .sortAttr)
        bindUnder("sort", "x", .sortNameNumeric)
        bindUnder("sort", "Enter", .sortToggleDirection)
        // 1 キーショートカット
        bind("s-s", .sortTimeAsc)
        bind("c-s-x", .sortNameAsc)
        bind("a-s", .sortExtAsc)
        bind("c-a-s", .sortTimeDesc)

        // §3.9 表示制御
        bind("c-=", .fontLarger)
        bind("c--", .fontSmaller)
        bind("[", .windowFullscreenToggle)
        // ウインドウの透過（あふw 由来）。真っ透明にはならないよう下限を設けてある
        bind("s-[", .windowTranslucent)
        bind("c-s-[", .windowOpaque)
        bind("a-[", .windowMoreTranslucent)
        bind("c-a-[", .windowLessTranslucent)
        bind("1", .paneColumns1)
        bind("2", .paneColumns2)
        bind("3", .paneColumns3)
        bind("]", .paneMaximize)
        bind("s-]", .paneEqualize)
        bind("c-]", .messageMaximize)
        bind("c-s-]", .messageRestore)
        bind("c-s-.", .viewHiddenToggle)
        bind("F5", .paneReloadBoth)
        // セパレータ移動とメッセージ窓スクロール。どの向きかは実行時に chord から読む
        for arrow in ["Up", "Down", "Left", "Right"] {
            bind("c-a-\(arrow)", .splitterMove)
            bind("s-\(arrow)", .messageScroll)
        }
        // 一覧の背景（一色 ⇔ 1 行おき）。見え方の切り替えなので c-s-. の隣に置く
        bind("c-a-.", .settingsRowStyleToggle)

        // §3.11 エディタ・§3.14 ランチャと設定
        bind("e", .editorOpen)
        bind("s-e", .editorNew)
        bind("c-s-e", .editorPlain)
        bind("b", .launcherApps)
        bind("s-b", .launcherTerminal)
        bind("c-s-b", .launcherCliTools)
        bind("c-a-b", .launcherTest)
        bind("z", .settings)
        bind("s-z", .settingsSizeUnitToggle)
        bind("c-s-z", .settingsTextConfig)
        // 画面の明るさを システム → ライト → ダーク と回す。Z の設定まわりに寄せた
        bind("c-a-z", .settingsAppearanceCycle)

        // §3.13 窓の状態の保存
        bind("'", .panePush)
        bind("s-'", .panePop)
        // 4〜9 の 6 枠。どの数字が押されたかは実行時に chord から読む。
        for digit in 4...9 {
            bind("\(digit)", .sessionSave)
            bind("s-\(digit)", .sessionRestore)
        }
        bind("0", .sessionList)

        // §3.10 クリップボード。
        // 一覧にフォーカスがある間だけ AfxMac が受ける（入力欄では OS 標準に譲る）
        bind("c-c", .clipboardCopy)
        bind("c-v", .clipboardPaste)
        bind("c-a-v", .clipboardPasteMove)

        // §3.10 情報・ツール・コンテキストメニュー
        bind("-", .menuContext)
        bind("s--", .menuDropToOpposite)
        bind("/", .infoApp)
        bind("s-/", .infoSystem)
        bind("a-/", .toolActivityMonitor)
        bind("c-a-/", .toolSystemSettings)

        // §3.14 ヘルプ
        bind("F1", .help)
        bind("s-F1", .helpFunctionKeys)
        // ⌘⇧⌥ + 任意の英数字 → そのキーが何をするかを出す
        map.bindAlphanumerics(
            modifiers: [.command, .shift, .option], to: .command(.helpForKey), in: .filer)

        return map
    }
}
