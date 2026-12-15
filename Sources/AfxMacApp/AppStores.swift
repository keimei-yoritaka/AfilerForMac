import AppKit
import AfxCore

/// ウィンドウをまたいで共有する設定の置き場。
/// すべて `~/Library/Application Support/AfxMac/` のテキストファイル。
@MainActor
final class AppStores {
    /// `J` で飛ぶ場所。`;` で足したものもここに入る（一覧は 1 つに統合した）
    let places: PlaceStore
    let patterns: PatternStore  // マスクとワイルドカードマークで共用
    let menus: MenuStore        // ランチャ等のメニューファイル
    let settings: Settings
    /// 配色（theme.conf）
    let theme: ThemeStore
    let sessions: SessionStore

    /// - Parameter base: 置き場所。既定は `~/Library/Application Support/AfxMac/`。
    ///   `examples/` を作るときだけ別の場所を指す（`DefaultsDump`）。
    init(base: URL = AppPaths.supportDirectory) {
        places = PlaceStore(
            fileURL: base.appendingPathComponent("places.conf"),
            defaults: AppStores.defaultPlaces,
            header: AppStores.placesHeader)
        AppStores.absorbOldBookmarks(into: places, base: base)
        patterns = PatternStore(fileURL: base.appendingPathComponent("patterns.conf"))
        menus = MenuStore(directory: base)
        settings = Settings(fileURL: base.appendingPathComponent("settings.conf"))
        theme = ThemeStore(fileURL: base.appendingPathComponent("theme.conf"))
        sessions = SessionStore(fileURL: base.appendingPathComponent("sessions.json"))
    }

    static let placesHeader = """
        # J で飛ぶ場所。1 行 1 件で「ラベル = パス」と書きます。
        #
        #   ラベルがそのままメニューに出ます。日本語でも構いません。
        #   上から順に 0 1 2 … 9 a b … のショートカットが振られるので、
        #   よく使う場所を上に並べてください。
        #   パスは ~ で始められます。存在しない場所は黙って飛ばされます。
        #
        # 変更を反映するにはアプリを再起動してください。
        """

    /// 旧 `bookmarks.conf` を `places.conf` へ引っ越す。
    ///
    /// 一覧を 1 つに統合したときの後始末。**元のファイルは消さずに残す**
    /// （`.migrated` を付けて退ける）ので、取り違えても戻せる。
    /// 引っ越し済みの環境では何もしない。
    private static func absorbOldBookmarks(into store: PlaceStore, base: URL) {
        let old = base.appendingPathComponent("bookmarks.conf")
        guard FileManager.default.fileExists(atPath: old.path),
              let text = try? String(contentsOf: old, encoding: .utf8) else { return }

        let moved = store.absorb(PlaceStore.parse(text))
        let retired = base.appendingPathComponent("bookmarks.conf.migrated")
        try? FileManager.default.removeItem(at: retired)
        try? FileManager.default.moveItem(at: old, to: retired)

        if moved > 0 {
            FileHandle.standardError.write(
                Data("bookmarks.conf の \(moved) 件を places.conf へ移しました\n".utf8))
        }
    }

    /// `J` のあとに押す 1 打は**行の位置**で決まる（上から `0` `1` … `9` `a` `b` …）ので、
    /// ラベルは素直な名前でよい。
    ///
    /// 以前は「頭文字 1 打で決定」だったため `jhome` `kdesktop` のように
    /// 接頭辞を付けてばらけさせていたが、その仕掛けは無くなった。
    /// **すでに `places.conf` がある環境はそのまま動く**（並べ替えたければ手で直す）。
    static var defaultPlaces: [Place] {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let list: [Place] = [
            Place(label: "ホーム", url: home),
            Place(label: "デスクトップ", url: home.appendingPathComponent("Desktop")),
            Place(label: "ダウンロード", url: home.appendingPathComponent("Downloads")),
            Place(label: "書類", url: home.appendingPathComponent("Documents")),
            Place(label: "アプリケーション", url: URL(fileURLWithPath: "/Applications")),
            Place(label: "tmp", url: URL(fileURLWithPath: "/tmp")),
            Place(label: "ルート", url: URL(fileURLWithPath: "/")),
        ]
        return list.filter { FileManager.default.fileExists(atPath: $0.url.path) }
    }

    /// `L` のボリューム一覧。マウント済みボリューム + よく使う場所。
    static func volumePlaces() -> [Place] {
        var list: [Place] = []
        let home = FileManager.default.homeDirectoryForCurrentUser
        list.append(Place(label: "/ (起動ディスク)", url: URL(fileURLWithPath: "/")))
        list.append(Place(label: "~ (ホーム)", url: home))

        let iCloud = home.appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs")
        if FileManager.default.fileExists(atPath: iCloud.path) {
            list.append(Place(label: "iCloud Drive", url: iCloud))
        }

        let keys: [URLResourceKey] = [.volumeNameKey, .volumeIsRemovableKey, .volumeIsInternalKey]
        let mounted = FileManager.default.mountedVolumeURLs(
            includingResourceValuesForKeys: keys, options: [.skipHiddenVolumes]) ?? []
        for url in mounted {
            let name = (try? url.resourceValues(forKeys: [.volumeNameKey]).volumeName) ?? url.lastPathComponent
            guard url.path != "/" else { continue }
            list.append(Place(label: name, url: url))
        }
        return list
    }
}
