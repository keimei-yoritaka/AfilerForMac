import Foundation

/// ジャンプ先やブックマークの 1 件。
public struct Place: Sendable, Hashable {
    public let label: String
    public let url: URL

    /// メニューで 1 打選択に使う先頭文字。ラベルの 1 文字目。
    public var key: Character? { label.first.map { Character($0.lowercased()) } }

    public init(label: String, url: URL) {
        self.label = label
        self.url = url
    }
}

/// `ラベル = パス` を 1 行ずつ並べたテキストファイル。
///
/// あふw の「各種登録−フォルダ」と「ブックマーク」に相当する。
/// メニューでは**上から順に `0` `1` … `9` `a` `b` … のショートカット**が振られるので、
/// `J` `0` のような 2 ストロークで飛べる。ラベルは素直な名前でよい
/// （頭文字で選ぶ仕掛けだった頃の名残で、接頭辞の付いた古い設定もそのまま動く）。
public final class PlaceStore {

    public let fileURL: URL
    public private(set) var places: [Place] = []
    /// ファイルの先頭に置く説明（`#` で始まる行）。書き換え方が分かるように付ける
    private let header: String

    public init(fileURL: URL, defaults: [Place] = [], header: String = "") {
        self.fileURL = fileURL
        self.header = header
        load()
        if places.isEmpty && !defaults.isEmpty {
            places = defaults
            save()
        }
    }

    public func load() {
        guard let text = try? String(contentsOf: fileURL, encoding: .utf8) else { return }
        places = Self.parse(text)
    }

    public func save() {
        let body = places
            .map { "\($0.label) = \(Self.abbreviate($0.url))" }
            .joined(separator: "\n") + "\n"
        let text = header.isEmpty ? body : header + "\n" + body
        try? FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? text.write(to: fileURL, atomically: true, encoding: .utf8)
    }

    /// 登録済みなら外し、未登録なら足す（あふw の add/del トグル）
    /// - Returns: 追加したら true
    @discardableResult
    public func toggle(_ url: URL, label: String) -> Bool {
        let standardized = url.standardizedFileURL
        if let index = places.firstIndex(where: { $0.url.standardizedFileURL == standardized }) {
            places.remove(at: index)
            save()
            return false
        }
        places.append(Place(label: label, url: standardized))
        save()
        return true
    }

    /// 別のファイルにあった登録を取り込む。
    ///
    /// `bookmarks.conf` を `places.conf` に一本化したときの引っ越しに使う。
    /// **すでに同じ場所が入っていれば足さない。**
    /// - Returns: 実際に足した数
    @discardableResult
    public func absorb(_ incoming: [Place]) -> Int {
        let existing = Set(places.map { $0.url.standardizedFileURL.path })
        let added = incoming.filter { !existing.contains($0.url.standardizedFileURL.path) }
        guard !added.isEmpty else { return 0 }
        places.append(contentsOf: added)
        save()
        return added.count
    }

    public func contains(_ url: URL) -> Bool {
        let standardized = url.standardizedFileURL
        return places.contains { $0.url.standardizedFileURL == standardized }
    }

    // MARK: - 読み書き

    public static func parse(_ text: String) -> [Place] {
        var result: [Place] = []
        for rawLine in text.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("#") { continue }
            guard let equals = line.firstIndex(of: "=") else { continue }
            let label = line[line.startIndex..<equals].trimmingCharacters(in: .whitespaces)
            let path = line[line.index(after: equals)...].trimmingCharacters(in: .whitespaces)
            if label.isEmpty || path.isEmpty { continue }
            result.append(Place(label: label, url: expand(path)))
        }
        return result
    }

    /// `~/…` を展開して絶対パスの URL にする
    public static func expand(_ path: String) -> URL {
        URL(fileURLWithPath: (path as NSString).expandingTildeInPath).standardizedFileURL
    }

    static func abbreviate(_ url: URL) -> String {
        let home = NSHomeDirectory()
        let path = url.path
        if path == home { return "~" }
        if path.hasPrefix(home + "/") { return "~" + path.dropFirst(home.count) }
        return path
    }
}
