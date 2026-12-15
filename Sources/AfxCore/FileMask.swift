import Darwin
import Foundation

/// `*.pdf` のようなワイルドカードの集合。
/// ファイルマスク（表示の絞り込み）とワイルドカードマークの両方で使う。
public struct FileMask: Sendable, Hashable {
    public let patterns: [String]

    public init(patterns: [String]) {
        self.patterns = patterns.filter { !$0.isEmpty }
    }

    /// `*.jpg;*.png` や `*.jpg *.png` を受け取る
    public static func parse(_ text: String) -> FileMask {
        let parts = text
            .split(whereSeparator: { $0 == ";" || $0 == "," || $0.isWhitespace })
            .map(String.init)
        return FileMask(patterns: parts)
    }

    public static let all = FileMask(patterns: ["*"])

    /// 何も絞り込まない状態か
    public var matchesEverything: Bool {
        patterns.isEmpty || patterns.contains("*") || patterns.contains("*.*")
    }

    public var displayText: String {
        matchesEverything ? "*" : patterns.joined(separator: ";")
    }

    /// 大文字・小文字を区別せずに照合する。
    /// 自前でグロブを書かずに `fnmatch(3)` を使うのは、`[abc]` や `?` の扱いを
    /// シェルと揃えられるため。
    public func matches(_ name: String) -> Bool {
        if matchesEverything { return true }
        // 比較の前に必ず NFC へ揃える（macOS は NFD 混在）
        let normalized = name.precomposedStringWithCanonicalMapping
        for pattern in patterns {
            let normalizedPattern = pattern.precomposedStringWithCanonicalMapping
            if fnmatch(normalizedPattern, normalized, FNM_CASEFOLD) == 0 { return true }
        }
        return false
    }
}
