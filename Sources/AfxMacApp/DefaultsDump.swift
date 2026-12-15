import AfxCore
import AppKit

/// 既定の設定ファイル一式を書き出して終わる開発用の道具。
///
///     AFXMAC_DUMP_DEFAULTS=examples ./build/AfxMac.app/Contents/MacOS/AfxMacApp
///
/// リポジトリの `examples/` はこれで作る。**手で書き写さない。**
/// 初回起動と**同じ経路**（`KeymapTemplate` と `AppStores` の初期化）を通すので、
/// 書き出したものは実際に配られるものと一字一句同じになる。
@MainActor
enum DefaultsDump {

    /// 初回起動が作るファイル。作り直すときはこれだけ消す。
    static let fileNames = [
        "keymap.conf", "settings.conf", "theme.conf", "places.conf", "patterns.conf",
        "launcher.menu", "command.menu", "afxtest.menu",
    ]

    /// - Returns: 書き出せたら true
    @discardableResult
    static func write(to directory: URL) -> Bool {
        let target = directory.standardizedFileURL

        // 実際の設定ディレクトリを指されたら断る。作り直しのために既存を消すので、
        // 取り違えると利用者の設定が消える。
        guard target.path != AppPaths.supportDirectory.standardizedFileURL.path else {
            report("実際の設定ディレクトリには書き出せません: \(target.path)")
            return false
        }

        do {
            try FileManager.default.createDirectory(
                at: target, withIntermediateDirectories: true)
        } catch {
            report("ディレクトリを作れません: \(error.localizedDescription)")
            return false
        }

        // 作り直せるように、いま置いてあるものを先に外す。
        // `KeymapTemplate` も `MenuStore` も「無いときだけ書く」作りのため。
        for name in fileNames {
            try? FileManager.default.removeItem(at: target.appendingPathComponent(name))
        }

        KeymapTemplate.createIfNeeded(at: target.appendingPathComponent("keymap.conf"))
        // 残りは初期化がそのまま既定を書き出す
        _ = AppStores(base: target)

        let written = fileNames.filter {
            FileManager.default.fileExists(atPath: target.appendingPathComponent($0).path)
        }
        report("書き出しました: \(target.path)  (\(written.count)/\(fileNames.count) ファイル)")
        return written.count == fileNames.count
    }

    private static func report(_ text: String) {
        FileHandle.standardError.write(Data("dump-defaults: \(text)\n".utf8))
    }
}
