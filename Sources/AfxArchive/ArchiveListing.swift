import Foundation

/// 書庫の中の 1 項目
public struct ArchiveItem: Sendable, Hashable {
    /// 書庫の中での相対パス（`src/sub/b c.txt`）
    public let path: String
    public let isDirectory: Bool
    public let size: Int64
    public let modificationDate: Date?

    public init(path: String, isDirectory: Bool, size: Int64, modificationDate: Date?) {
        self.path = path
        self.isDirectory = isDirectory
        self.size = size
        self.modificationDate = modificationDate
    }

    public var name: String { (path as NSString).lastPathComponent }
    /// 直上のディレクトリ（ルート直下なら ""）
    public var parentPath: String {
        let parent = (path as NSString).deletingLastPathComponent
        return parent == "." ? "" : parent
    }
}

/// `bsdtar -tvf` の出力を読む。
///
/// 出力は `ls -l` と同じ並び:
///
///     -rw-r--r--  0 501    0           6 Aug 26 14:21 src/a.txt
///     drwxr-xr-x  0 501    0           0 Jan  2  2020 src/sub/
///
/// 機械可読な形式が無いので自前で読む。名前に空白が入るため、
/// **8 つ目のフィールド以降をすべて名前として扱う**のが要点。
public enum ArchiveListing {

    public static func parse(_ output: String, now: Date = Date()) -> [ArchiveItem] {
        var items: [ArchiveItem] = []
        for rawLine in output.components(separatedBy: .newlines) {
            guard let item = parseLine(rawLine, now: now) else { continue }
            items.append(item)
        }
        return items
    }

    static func parseLine(_ rawLine: String, now: Date) -> ArchiveItem? {
        let line = rawLine.trimmingCharacters(in: .whitespaces)
        guard !line.isEmpty else { return nil }

        // 先頭 8 フィールド（mode, links, owner, group, size, 月, 日, 時刻または年）を切り出す
        var fields: [Substring] = []
        var cursor = Substring(line)
        for _ in 0..<8 {
            cursor = cursor.drop(while: { $0 == " " })
            let field = cursor.prefix(while: { $0 != " " })
            guard !field.isEmpty else { return nil }
            fields.append(field)
            cursor = cursor.dropFirst(field.count)
        }
        let name = String(cursor.drop(while: { $0 == " " }))
        guard !name.isEmpty else { return nil }

        let mode = fields[0]
        guard mode.count >= 10 else { return nil }
        // 末尾が "/" のものもディレクトリ（zip の作り方によって mode が付かないことがある）
        let isDirectory = mode.first == "d" || name.hasSuffix("/")

        let size = Int64(fields[4]) ?? 0
        let date = parseDate(month: fields[5], day: fields[6], timeOrYear: fields[7], now: now)

        // シンボリックリンクは "link -> target" と出るので、矢印以降を落とす
        var path = name
        if mode.first == "l", let arrow = path.range(of: " -> ") {
            path = String(path[path.startIndex..<arrow.lowerBound])
        }
        while path.hasSuffix("/") { path.removeLast() }
        guard !path.isEmpty, path != "." else { return nil }

        return ArchiveItem(
            path: path, isDirectory: isDirectory, size: size, modificationDate: date)
    }

    /// `Aug 26 14:21`（今年）と `Jan  2  2020`（それ以外）の 2 通りを読む
    static func parseDate(
        month: Substring, day: Substring, timeOrYear: Substring, now: Date
    ) -> Date? {
        let months = ["jan", "feb", "mar", "apr", "may", "jun",
                      "jul", "aug", "sep", "oct", "nov", "dec"]
        guard let monthIndex = months.firstIndex(of: month.lowercased()),
              let dayValue = Int(day) else { return nil }

        var components = DateComponents()
        components.month = monthIndex + 1
        components.day = dayValue

        if timeOrYear.contains(":") {
            let parts = timeOrYear.split(separator: ":")
            components.hour = parts.count > 0 ? Int(parts[0]) : 0
            components.minute = parts.count > 1 ? Int(parts[1]) : 0
            // 年が省かれているものは「今年」。ただし未来になるなら去年とみなす。
            let year = Calendar.current.component(.year, from: now)
            components.year = year
            if let candidate = Calendar.current.date(from: components), candidate > now {
                components.year = year - 1
            }
        } else {
            components.year = Int(timeOrYear)
        }
        return Calendar.current.date(from: components)
    }

    // MARK: - 階層の組み立て

    /// 指定した階層に**直接**属する項目だけを返す。
    ///
    /// 書庫によっては中間ディレクトリの項目が入っていないことがあるので、
    /// 深い項目のパスから**足りないディレクトリを補う**。
    public static func children(of directory: String, in items: [ArchiveItem]) -> [ArchiveItem] {
        let prefix = directory.isEmpty ? "" : directory + "/"
        var result: [String: ArchiveItem] = [:]

        for item in items {
            guard item.path.hasPrefix(prefix) else { continue }
            let relative = String(item.path.dropFirst(prefix.count))
            guard !relative.isEmpty else { continue }

            if let slash = relative.firstIndex(of: "/") {
                // もっと深いところにある → その手前のディレクトリを補う
                let name = String(relative[relative.startIndex..<slash])
                let path = prefix + name
                if result[name] == nil {
                    result[name] = ArchiveItem(
                        path: path, isDirectory: true, size: 0, modificationDate: nil)
                }
            } else {
                // 直下の項目。補ったディレクトリより本物を優先する。
                result[relative] = item
            }
        }
        return result.values.sorted { $0.path < $1.path }
    }
}
