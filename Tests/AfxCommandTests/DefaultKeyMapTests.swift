import Testing
@testable import AfxCommand

@Suite("既定キーマップ")
struct DefaultKeyMapTests {

    @Test("全 CommandID に割り当てがある")
    func everyCommandIsReachable() {
        let map = DefaultKeyMap.make()
        var reachable = Set<CommandID>()
        for item in map.listing(for: .filer) {
            if case .command(let id) = item.binding { reachable.insert(id) }
        }
        for item in map.prefixListing(for: .filer, prefix: "sort") {
            if case .command(let id) = item.binding { reachable.insert(id) }
        }
        // ^-[a-z0-9] のようなまとめ割り当ても届く扱いにする
        for item in map.wildcardListing(for: .filer) {
            if case .command(let id) = item.binding { reachable.insert(id) }
        }
        let missing = Set(CommandID.allCases).subtracting(reachable)
        #expect(missing.isEmpty, "割り当てが無い CommandID: \(missing.map(\.rawValue).sorted())")
    }

    @Test("^-[a-z0-9] はまとめて頭文字ジャンプに割り当たる")
    func alphanumericWildcard() throws {
        let map = DefaultKeyMap.make()
        for token in ["^-a", "^-z", "^-0", "^-9"] {
            #expect(map.binding(for: try KeyChord.parse(token), in: .filer) == .command(.jumpFirstChar))
        }
        // 記号や特殊キーは対象外
        #expect(map.binding(for: try KeyChord.parse("^-;"), in: .filer) == nil)
        #expect(map.binding(for: try KeyChord.parse("^-Up"), in: .filer) == nil)
        // 修飾子が違えば当たらない
        #expect(map.binding(for: try KeyChord.parse("^-s-a"), in: .filer) == nil)
    }

    @Test("個別の割り当てはワイルドカードより優先される")
    func explicitBindingWins() throws {
        var map = KeyMap()
        map.bindAlphanumerics(modifiers: [.control], to: .command(.jumpFirstChar), in: .filer)
        map.bind(try KeyChord.parse("^-q"), to: .command(.appQuit), in: .filer)

        #expect(map.binding(for: try KeyChord.parse("^-q"), in: .filer) == .command(.appQuit))
        #expect(map.binding(for: try KeyChord.parse("^-a"), in: .filer) == .command(.jumpFirstChar))
    }

    @Test("左右矢印は窓の移動、親ディレクトリは BS に一本化されている")
    func arrowsMoveBetweenPanes() throws {
        let map = DefaultKeyMap.make()
        #expect(map.binding(for: try KeyChord.parse("Left"), in: .filer) == .command(.paneMoveLeft))
        #expect(map.binding(for: try KeyChord.parse("Right"), in: .filer) == .command(.paneMoveRight))
        #expect(map.binding(for: try KeyChord.parse("BS"), in: .filer) == .command(.navParent))
    }

    @Test("OS が奪う組み合わせを使っていない（docs/keymap.md §5.1）")
    func avoidsSystemReservedChords() throws {
        let map = DefaultKeyMap.make()
        // アプリ側から奪えないことが分かっている組み合わせ
        let reserved = ["c-Space", "c-Tab", "c-`", "c-s-3", "c-s-4", "c-s-5",
                        "c-s-q", "c-s-/", "c-a-d", "^-Up", "^-Down", "^-Left", "^-Right"]
        for token in reserved {
            let chord = try KeyChord.parse(token)
            #expect(map.binding(for: chord, in: .filer) == nil,
                    "\(token) は OS が握っているので割り当ててはいけない")
        }
    }

    @Test("⌘ の割り当ては docs で許可したものだけ")
    func commandChordsAreDeliberate() {
        let map = DefaultKeyMap.make()
        let commandChords = Set(map.listing(for: .filer)
            .filter { $0.chord.modifiers.contains(.command) }
            .map(\.chord.token))

        // docs/keymap.md §3 で ⌘ を使うと決めたものの全部。
        // ここに無いものが増えたら、OS と衝突しないか確かめてから追加すること。
        let allowed: Set<String> = [
            "c-Up", "c-Down", "c-Enter",        // §3.1 先頭/末尾/関連付け実行
            "c-s-j", "c-s-g",                   // §3.2 逆窓へパス入力 / 書類へジャンプ
            "c-s-f",                            // §3.7 grep
            "c-a-c", "c-a-m",                   // §3.5 出力先を指定してコピー/移動
            "c-s-t", "c-s-y",                   // §3.5 単窓のコピー/移動
            "c-s-r",                            // §3.5 一括リネーム
            "c-s-x", "c-a-s",                   // §3.6 ソートの 1 キーショートカット
            "c-=", "c--", "c-]", "c-s-]",       // §3.9 文字サイズ / メッセージ窓
            "c-s-.",                            // §3.9 隠しファイル表示（AfxMac 追加）
            "c-s-e", "c-s-b", "c-a-b", "c-s-z", // §3.11/§3.14 エディタ・ランチャ・設定
            "c-a-z", "c-a-.",                   // §3.9 画面の明るさ / 一覧の背景
            "c-s-[", "c-a-[",                   // §3.9 透過の解除 / 薄く
            "c-a-Up", "c-a-Down", "c-a-Left", "c-a-Right",  // §3.9 セパレータ移動
            "c-a-/",                            // §3.10 システム設定を開く
            "c-c", "c-v", "c-a-v",              // §3.10 クリップボード（一覧フォーカス時のみ）
            "c-d",                              // §3.5 複製（Finder の ⌘D）
            "c-s-p", "c-s-u",                   // §3.8 圧縮・展開
            "c-s-i", "c-s-n",                   // §3.10 情報を見る / ファイル名のみコピー
        ]
        #expect(commandChords == allowed,
                "想定外: \(commandChords.subtracting(allowed).sorted()) / 消えた: \(allowed.subtracting(commandChords).sorted())")
    }
}

@Suite("編集メニューとの棲み分け")
struct EditMenuCoexistenceTests {

    /// `⌘A` `⌘X` `⌘Z` はテキスト欄で OS 標準として使う（docs/keymap.md §1）。
    /// filer 側で拾ってしまうと、入力欄で全選択も切り取りもできなくなる。
    @Test("⌘A / ⌘X / ⌘Z は filer に割り当てない")
    func editingKeysAreLeftToTheSystem() {
        let map = DefaultKeyMap.make()
        for token in ["c-a", "c-x", "c-z"] {
            let chord = try! KeyChord.parse(token)
            #expect(map.binding(for: chord, in: .filer) == nil,
                    "\(token) は編集メニューに譲る約束")
        }
    }

    /// `⌘C` `⌘V` は**一覧にフォーカスがあるときだけ** AfxMac のクリップボード操作。
    /// テキスト欄では編集メニュー側が有効になるので、両立する。
    @Test("⌘C / ⌘V は filer のクリップボード操作")
    func clipboardKeysStayWithTheFiler() {
        let map = DefaultKeyMap.make()
        #expect(map.binding(for: try! KeyChord.parse("c-c"), in: .filer)
            == .command(.clipboardCopy))
        #expect(map.binding(for: try! KeyChord.parse("c-v"), in: .filer)
            == .command(.clipboardPaste))
    }
}
