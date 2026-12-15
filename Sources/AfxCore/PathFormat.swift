import Foundation

/// パスをクリップボードへ渡すときの形。
public enum PathStyle: String, Sendable, CaseIterable {
    /// `/a/b/c.txt`
    case full
    /// `/a/b`
    case directory
    /// `c.txt`
    case name
    /// `c`（拡張子を除いた名前）
    case stem
    /// `file:///a/b/c.txt`
    case fileURL
}

/// 複数を並べるときの区切り。
public enum PathSeparator: String, Sendable, CaseIterable {
    case newline, space, comma

    public var text: String {
        switch self {
        case .newline: "\n"
        case .space: " "
        case .comma: ", "
        }
    }
}

/// パスの文字列を組み立てる。
///
/// 引用は `CommandRunner.quote`（シングルクォート）を使い回す。
/// マクロ展開（`$MS` など）と同じ流儀にしておかないと、
/// 「あふのマクロに貼ったら壊れた」が起きるため。
public enum PathFormat {

    public static func pieces(for urls: [URL], style: PathStyle) -> [String] {
        urls.map { url in
            // ディレクトリの URL は末尾に `/` が付くことがある。
            // `.path` はそれを落とすが、`.absoluteString` は残す（そちらは残ってよい）。
            let url = url.standardizedFileURL
            switch style {
            case .full: return url.path
            case .directory: return url.deletingLastPathComponent().path
            case .name: return url.lastPathComponent
            case .stem: return (url.lastPathComponent as NSString).deletingPathExtension
            case .fileURL: return url.absoluteString
            }
        }
    }

    public static func text(
        for urls: [URL],
        style: PathStyle,
        separator: PathSeparator = .newline,
        quoted: Bool = false,
        removingDuplicates: Bool = false
    ) -> String {
        var list = pieces(for: urls, style: style)
        if removingDuplicates {
            // 同じディレクトリのファイルを 3 つマークしていたら、
            // 「ディレクトリのみ」は 3 行とも同じになる。並び順は保ったまま畳む。
            var seen = Set<String>()
            list = list.filter { seen.insert($0).inserted }
        }
        if quoted { list = list.map(CommandRunner.quote) }
        return list.joined(separator: separator.text)
    }
}
