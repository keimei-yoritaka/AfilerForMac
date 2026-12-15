import AfxCommand
import Foundation

/// 初回起動時に置く `keymap.conf` の雛形。
///
/// 中身はすべてコメントにしてある。**置いただけでは何も変わらない**が、
/// 「何が書けるのか」がファイルを開けば分かる状態にしておくための土台。
enum KeymapTemplate {

    static func createIfNeeded(at url: URL) {
        guard !FileManager.default.fileExists(atPath: url.path) else { return }
        try? FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? text.write(to: url, atomically: true, encoding: .utf8)
    }

    static var text: String {
        header + KeyMapWriter.conf(for: DefaultKeyMap.make())
    }

    private static var header: String {
        """
        # AfxMac キー割り当て
        #
        # ここに書いたものが既定の割り当てを上書きします。
        # 書かなかったキーは既定のままです。消しても壊れません。
        # 変更を反映するにはアプリを再起動してください。
        #
        # ── 書き方 ──────────────────────────────────────────
        #   <キー> = <コマンド>
        #
        # 修飾子:  c- = Command(⌘)   s- = Shift(⇧)   a- = Option(⌥)   ^- = Control(⌃)
        #   組み合わせは順不同。例) c-s-x  a-Up  ^-a
        #
        # キーは US 配列の刻印で書きます。Shift が要る記号は s- を付けます。
        #   ':' → s-;      '*' → s-8      '_' → s--      '+' → s-=      '~' → s-`
        #
        # 特殊キー: Enter BS Tab Space Esc Up Down Left Right PgUp PgDn Home End F1〜F12
        #
        # ── コマンド名の調べ方 ──────────────────────────────
        #   アプリで F1 を押すと、いまの割り当てが下のメッセージ窓に一覧表示されます。
        #   右側に出る cursor.up / copy.toOpposite のような文字列がコマンド名です。
        #
        # ────────────────────────────────────────────────────

        [filer]

        # ── ここに書けるもの ────────────────────────────────
        #
        # 外部コマンド（置換マクロが使えます。単体の値は自分で引用符を付けてください）
        #   $F カーソルのファイル名   $W 拡張子を除いた名前   $E 拡張子
        #   $P 自窓のパス            $O 逆窓のパス           $L / $R 左窓 / 右窓
        #   $MF マークしたファイル（フルパス・自動で引用されます）  $MS 名前だけ
        #   $~ 設定ディレクトリ      $V"NAME" 環境変数
        #
        #   F9  = opendiff "$P/$F" "$O/$F"
        #   F10 = touch $MF
        #
        # 内部命令
        #   F7 = &EACH -O sips -s format png "$P/$F" --out "$O/$W.png"
        #   F2 = &MENU $~/afxtest.menu
        #
        # ── 注意 ────────────────────────────────────────────
        #   行を消しても、そのキーが使えなくなるわけではありません（既定に戻ります）。
        #   割り当てを変えたいときは、行を書き換えてください。
        #   このファイルごと削除すれば、すべて既定に戻ります（次回起動時に作り直されます）。
        #
        # ────────────────────────────────────────────────────
        # 以下は既定の割り当てです。そのまま書き換えて使ってください。

        
        """
    }
}
