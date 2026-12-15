import Foundation

/// 配下のディレクトリを辿る検索。
/// 名前検索（`s-F`）と内容検索（`⌘⇧F`）の両方をここで扱う。
public enum FileSearcher {

    public struct Hit: Sendable, Hashable {
        public let url: URL
        /// 検索起点からの相対パス
        public let relativePath: String
        /// 内容検索のときだけ入る
        public let lineNumber: Int?
        public let lineText: String?

        public init(url: URL, relativePath: String, lineNumber: Int? = nil, lineText: String? = nil) {
            self.url = url
            self.relativePath = relativePath
            self.lineNumber = lineNumber
            self.lineText = lineText
        }
    }

    /// 打ち切り件数。これを超えたら探すのをやめる（巨大なツリーで固まらせない）
    public static let defaultLimit = 2000

    // MARK: - 名前で探す

    public static func findByName(
        root: URL,
        pattern: String,
        showHidden: Bool,
        limit: Int = defaultLimit
    ) async -> [Hit] {
        // ワイルドカードが 1 つも無ければ部分一致として扱う（あふw の「常に部分一致」設定に相当）
        let mask = pattern.contains(where: { "*?[".contains($0) })
            ? FileMask.parse(pattern)
            : FileMask(patterns: ["*\(pattern)*"])

        return await walk(root: root, showHidden: showHidden, limit: limit) { url, relative, _ in
            mask.matches(url.lastPathComponent) ? [Hit(url: url, relativePath: relative)] : []
        }
    }

    // MARK: - 内容で探す

    public static func grep(
        root: URL,
        query: String,
        mask: FileMask,
        ignoreCase: Bool,
        showHidden: Bool,
        limit: Int = defaultLimit
    ) async -> [Hit] {
        guard !query.isEmpty else { return [] }
        let options: String.CompareOptions = ignoreCase ? [.caseInsensitive] : []

        return await walk(root: root, showHidden: showHidden, limit: limit) { url, relative, isDirectory in
            guard !isDirectory, mask.matches(url.lastPathComponent) else { return [] }
            guard let text = readText(at: url) else { return [] }

            var hits: [Hit] = []
            for (index, line) in text.split(separator: "\n", omittingEmptySubsequences: false).enumerated() {
                guard line.range(of: query, options: options) != nil else { continue }
                hits.append(Hit(
                    url: url, relativePath: relative,
                    lineNumber: index + 1,
                    lineText: String(line.prefix(200))))
                // 1 ファイルから出しすぎない
                if hits.count >= 20 { break }
            }
            return hits
        }
    }

    /// テキストとして読めれば読む。バイナリと巨大ファイルは飛ばす。
    static func readText(at url: URL) -> String? {
        let maxBytes = 8 * 1024 * 1024
        guard let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize,
              size > 0, size <= maxBytes,
              let data = try? Data(contentsOf: url) else { return nil }

        // 先頭に NUL があればバイナリとみなす
        if data.prefix(8192).contains(0) { return nil }

        if let text = String(data: data, encoding: .utf8) { return text }
        // 日本語のテキストは今でも SJIS / EUC-JP が混ざるので拾っておく
        if let text = String(data: data, encoding: .shiftJIS) { return text }
        if let text = String(data: data, encoding: .japaneseEUC) { return text }
        return nil
    }

    // MARK: - 走査

    private static func walk(
        root: URL,
        showHidden: Bool,
        limit: Int,
        collect: (_ url: URL, _ relativePath: String, _ isDirectory: Bool) -> [Hit]
    ) async -> [Hit] {
        var hits: [Hit] = []
        let prefix = root.standardizedFileURL.path

        var options: FileManager.DirectoryEnumerationOptions = []
        if !showHidden { options.insert(.skipsHiddenFiles) }

        guard let enumerator = FileManager.default.enumerator(
            at: root,
            includingPropertiesForKeys: [.isDirectoryKey, .fileSizeKey],
            options: options
        ) else { return hits }

        var checked = 0
        // for-in ではなく nextObject を回すのは、DirectoryEnumerator の
        // makeIterator が async コンテキストでは使えないため。
        while let url = enumerator.nextObject() as? URL {
            // 定期的に中断要求を見る。毎回見ると走査そのものが遅くなる。
            checked += 1
            if checked % 64 == 0, Task.isCancelled { break }
            if hits.count >= limit { break }

            let isDirectory = (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
            let path = url.standardizedFileURL.path
            let relative = path.hasPrefix(prefix + "/")
                ? String(path.dropFirst(prefix.count + 1))
                : url.lastPathComponent

            hits.append(contentsOf: collect(url, relative, isDirectory))
        }
        return hits
    }
}
