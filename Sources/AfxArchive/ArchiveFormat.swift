import Foundation

/// 扱える書庫の種類。
///
/// 読み取りは macOS 標準の `bsdtar`（libarchive 実装）に任せる。zip も tar 系も読める。
/// 作成は形式ごとに一番素直な標準コマンドを使い分ける。
public enum ArchiveFormat: String, Sendable, CaseIterable {
    case zip
    case tar
    case tarGz = "tar.gz"
    case tarBz2 = "tar.bz2"
    case tarXz = "tar.xz"
    case sevenZip = "7z"

    /// この形式で新しく固めるときの拡張子
    public var fileExtension: String { rawValue }

    public var label: String {
        switch self {
        case .zip: "zip（macOS の属性を保つ）"
        case .tar: "tar（無圧縮・最速）"
        case .tarGz: "tar.gz（標準的）"
        case .tarBz2: "tar.bz2（よく縮む）"
        case .tarXz: "tar.xz（最もよく縮む・遅い）"
        case .sevenZip: "7z（要 7zz）"
        }
    }

    /// 作成に外部ツールの導入が要るか
    public var needsExternalTool: Bool { self == .sevenZip }

    /// 展開・一覧で使える拡張子。ここに無い拡張子は書庫として扱わない。
    static let readableExtensions: Set<String> = [
        "zip", "tar", "gz", "tgz", "bz2", "tbz", "tbz2", "xz", "txz",
        "7z", "cpio", "jar", "war", "ipa", "xar", "pkg", "rar", "lzh", "lha",
    ]

    /// そのファイルを書庫として開けるか。`.tar.gz` のような二段の拡張子も見る。
    public static func isArchive(_ url: URL) -> Bool {
        let name = url.lastPathComponent.lowercased()
        guard let dot = name.lastIndex(of: ".") else { return false }
        let ext = String(name[name.index(after: dot)...])
        return readableExtensions.contains(ext)
    }

    /// 入力されたファイル名から形式を見分ける（`報告書.tar.gz` → `.tarGz`）。
    /// あふw と同じく、**打ち込んだ拡張子で圧縮形式が決まる**ようにするために使う。
    public static func from(fileName: String) -> ArchiveFormat? {
        let lowered = fileName.lowercased()
        // 二段の拡張子を先に見る
        for format in [ArchiveFormat.tarGz, .tarBz2, .tarXz] where lowered.hasSuffix("." + format.rawValue) {
            return format
        }
        if lowered.hasSuffix(".tgz") { return .tarGz }
        if lowered.hasSuffix(".tbz") || lowered.hasSuffix(".tbz2") { return .tarBz2 }
        if lowered.hasSuffix(".txz") { return .tarXz }
        for format in [ArchiveFormat.zip, .tar, .sevenZip] where lowered.hasSuffix("." + format.rawValue) {
            return format
        }
        return nil
    }

    /// 圧縮ダイアログに出す既定の書庫名。
    ///
    /// **いまの並び順で一番上に来る対象**の名前から作る（拡張子は落とす）。
    /// カレントディレクトリ名を当てると、展開したときに
    /// 「そのフォルダごと入っていた」ように見えて紛らわしいため。
    ///
    /// - Parameters:
    ///   - topmost: 選択のうち、一覧で一番上に来るものの名前
    ///   - isDirectory: それがフォルダなら true（フォルダに拡張子の概念は無いので落とさない）
    public static func suggestedName(
        topmost: String, isDirectory: Bool, format: ArchiveFormat = .zip
    ) -> String {
        let base = isDirectory ? topmost : (topmost as NSString).deletingPathExtension
        let safe = base.isEmpty ? "archive" : base
        return "\(safe).\(format.fileExtension)"
    }

    /// 展開したときに作るディレクトリ名（`x.tar.gz` → `x`）
    public static func baseName(of url: URL) -> String {
        var name = url.deletingPathExtension().lastPathComponent
        // .tar.gz / .tar.bz2 のような二段はもう一度落とす
        if (name as NSString).pathExtension.lowercased() == "tar" {
            name = (name as NSString).deletingPathExtension
        }
        return name
    }
}
