import AppKit
import AfxCommand
import AfxCore

/// `~/Library/Application Support/AfxMac/*.menu` の読み込みと、初回の雛形作成。
@MainActor
final class MenuStore {

    private let directory: URL

    init(directory: URL) {
        self.directory = directory
        createDefaultsIfNeeded()
    }

    func url(for name: String) -> URL {
        name.hasPrefix("/") ? URL(fileURLWithPath: name) : directory.appendingPathComponent(name)
    }

    func load(_ name: String) -> MenuFile.Result? {
        let url = self.url(for: name)
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        return MenuFile.parse(text)
    }

    // MARK: - 雛形

    private func createDefaultsIfNeeded() {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        for (name, body) in Self.defaults {
            let url = directory.appendingPathComponent(name)
            guard !FileManager.default.fileExists(atPath: url.path) else { continue }
            try? body.write(to: url, atomically: true, encoding: .utf8)
        }
    }

    /// 行の位置でショートカットが決まる（上から `0` `1` …）ので、ラベルは自由でよい
    static let defaults: [(String, String)] = [
        ("launcher.menu", """
        afx ランチャ
        ;右端の 0 1 2 … のキーで選べます。→ で command.menu に切り替わります。
        "Finder でこの場所を開く"        open "$P"
        "Terminal でこの場所を開く"      open -a Terminal "$P"
        "エディタで開く"                 open -e "$P/$F"
        "========"                     &NOP
        "設定ファイルの場所を開く"        open "$~"
        "ランチャを編集"                 open -e "$~/launcher.menu"
        ;R="command.menu"

        """),
        ("command.menu", """
        afx コマンド
        ;マークしたファイルに対する操作。← で launcher.menu に戻ります。
        "Finder で場所を表示"            open -R "$P/$F"
        "パスを表示"                     echo $MF
        "サイズを合計"                   du -ch $MF | tail -1
        "zip にまとめる"                 &EACHNW -O ditto -c -k --sequesterRsrc "$P/$F" "$O/$F.zip"
        "========"                     &NOP
        "このメニューを編集"              open -e "$~/command.menu"
        ;L="launcher.menu"

        """),
        ("afxtest.menu", """
        afx メニューのテスト
        ;メニューの書き方を試すための場所です。自由に書き換えてください。
        "マクロの展開結果を見る"          echo "F=$F W=$W E=$E P=$P O=$O"
        "マークしたファイル名"            echo $MS
        "何もしない"                     &NOP
        "この場所を逆窓にコピー"          &COPYTO "$O"
        "出力先を選んでコピー"            &COPYTO !

        """),
    ]
}
