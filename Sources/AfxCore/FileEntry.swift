import Foundation

/// ファイル一覧の 1 行分。列挙時に URLResourceValues をまとめて読み、以後は再取得しない。
public struct FileEntry: Sendable, Hashable {
    /// 親ディレクトリを表す擬似エントリか（".."）
    public let isParent: Bool
    public let url: URL
    /// 表示・比較用の名前。macOS の NFD/NFC 混在を避けるため NFC に正規化済み。
    public let name: String
    public let isDirectory: Bool
    public let isSymlink: Bool
    public let isHidden: Bool
    /// .app など、ディレクトリだが単一ファイルとして扱われるもの
    public let isPackage: Bool
    public let size: Int64
    /// ディスク上の占有サイズ
    public let allocatedSize: Int64
    public let modificationDate: Date

    /// 小文字化した拡張子（ドットを含まない）。無ければ空文字。
    public var ext: String {
        guard !isParent, !isDirectory || isPackage else { return "" }
        let e = (name as NSString).pathExtension
        return e.lowercased()
    }

    /// 拡張子を除いた名前
    public var stem: String {
        guard !isParent else { return name }
        return (name as NSString).deletingPathExtension
    }

    /// 一覧上でディレクトリとして振る舞うか（パッケージはファイル扱い）
    public var behavesAsDirectory: Bool { isDirectory && !isPackage }

    public init(
        isParent: Bool, url: URL, name: String, isDirectory: Bool, isSymlink: Bool,
        isHidden: Bool, isPackage: Bool, size: Int64, allocatedSize: Int64,
        modificationDate: Date
    ) {
        self.isParent = isParent
        self.url = url
        self.name = name
        self.isDirectory = isDirectory
        self.isSymlink = isSymlink
        self.isHidden = isHidden
        self.isPackage = isPackage
        self.size = size
        self.allocatedSize = allocatedSize
        self.modificationDate = modificationDate
    }

    /// 親ディレクトリ用の擬似エントリ
    public static func parent(of url: URL) -> FileEntry {
        FileEntry(
            isParent: true, url: url.deletingLastPathComponent(), name: "..",
            isDirectory: true, isSymlink: false, isHidden: false, isPackage: false,
            size: 0, allocatedSize: 0, modificationDate: .distantPast
        )
    }
}
