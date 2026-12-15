import Foundation

/// 同じ場所へコピーするときの名前。
///
/// `report.txt` → `report_copy.txt` のように、**拡張子の手前**に印を足す。
/// 末尾に足すと `report.txt_copy` になって拡張子が壊れ、
/// 関連付けもプレビューも効かなくなる。
public enum CopyName {

    public static let suffix = "_copy"

    /// - Returns: 拡張子を保ったまま `_copy` を足した名前
    public static func make(for name: String) -> String {
        guard let dot = extensionDot(in: name) else { return name + suffix }
        // 位置で差し込む。stem と ext に割って組み直すと、
        // `odd.` のような名前で末尾の `.` を落としてしまう
        return String(name[name.startIndex..<dot]) + suffix + String(name[dot...])
    }

    /// 拡張子を除いた部分。**リネームの入力欄で最初に選ばれる範囲**でもある。
    ///
    /// | 名前 | 返す |
    /// |---|---|
    /// | `report.txt` | `report` |
    /// | `report.tar.gz` | `report.tar`（最後の `.` で割る。Finder と同じ） |
    /// | `README` | `README` |
    /// | `.gitconfig` | `.gitconfig`（拡張子ではないので丸ごと） |
    /// | `.claude.json` | `.claude` |
    public static func stem(of name: String) -> String {
        guard let dot = extensionDot(in: name) else { return name }
        return String(name[name.startIndex..<dot])
    }

    /// 拡張子の区切りとみなす `.` の位置。無ければ nil。
    ///
    /// - `report.tar.gz` → 最後の `.`（`gz` の手前）
    /// - **`.gitconfig` → nil。** 先頭の `.` は隠しファイルの印であって区切りではない。
    ///   ここを間違えると `_copy.gitconfig` という別物になる
    /// - `.claude.json` → `json` の手前（隠しファイルでも拡張子はある）
    static func extensionDot(in name: String) -> String.Index? {
        let searchStart = name.hasPrefix(".") ? name.index(after: name.startIndex) : name.startIndex
        guard searchStart < name.endIndex else { return nil }
        return name[searchStart...].lastIndex(of: ".")
    }

    /// `directory` の中で、`source` のコピーとして使える実在しない URL を返す。
    ///
    /// `report_copy.txt` が既にあれば `report_copy 2.txt` … と増やす（`UniqueName` と同じ流儀）。
    /// **問い合わせない。** 同じ場所へのコピーは「複製したい」という意思表示なので、
    /// 名前がぶつかるたびに尋ねられても困る。
    public static func destination(for source: URL, in directory: URL) -> URL {
        let candidate = directory.appendingPathComponent(make(for: source.lastPathComponent))
        return UniqueName.make(for: candidate)
    }
}
