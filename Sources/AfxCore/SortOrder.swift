import Foundation

/// ソート属性。あふw の S メニュー（SS/SE/ST/SF/SA/SX）に対応する。
public enum SortKey: String, Sendable, CaseIterable {
    case name          // ファイル名（単純比較）
    case nameNumeric   // ファイル名（数値順） 2.txt < 10.txt
    case ext           // 拡張子
    case size          // サイズ
    case time          // 更新日時
    case attr          // 属性 + ファイル名

    public var label: String {
        switch self {
        case .name: "名前"
        case .nameNumeric: "名前(数値)"
        case .ext: "拡張子"
        case .size: "サイズ"
        case .time: "日時"
        case .attr: "属性"
        }
    }
}

public struct SortOrder: Sendable, Equatable {
    public var key: SortKey
    public var ascending: Bool
    /// ディレクトリを常に先頭に固める（あふw の既定挙動）
    public var directoriesFirst: Bool

    public init(key: SortKey = .nameNumeric, ascending: Bool = true, directoriesFirst: Bool = true) {
        self.key = key
        self.ascending = ascending
        self.directoriesFirst = directoriesFirst
    }

    public var label: String { "\(key.label)\(ascending ? "▲" : "▼")" }
}

public enum EntrySorter {
    /// ".." は常に先頭に固定し、ソート対象から外す。
    public static func sort(_ entries: [FileEntry], by order: SortOrder) -> [FileEntry] {
        let parents = entries.filter(\.isParent)
        let rest = entries.filter { !$0.isParent }

        let sorted = rest.sorted { lhs, rhs in
            if order.directoriesFirst, lhs.behavesAsDirectory != rhs.behavesAsDirectory {
                return lhs.behavesAsDirectory
            }
            let result = compare(lhs, rhs, key: order.key)
            if result != .orderedSame {
                return order.ascending ? result == .orderedAscending : result == .orderedDescending
            }
            // 同値のときは常に名前昇順で安定させる（降順でも並びが暴れないように）
            return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
        }
        return parents + sorted
    }

    static func compare(_ lhs: FileEntry, _ rhs: FileEntry, key: SortKey) -> ComparisonResult {
        switch key {
        case .name:
            return lhs.name.compare(rhs.name, options: [.caseInsensitive])
        case .nameNumeric:
            // localizedStandardCompare は Finder と同じ「数値混じりの自然順」
            return lhs.name.localizedStandardCompare(rhs.name)
        case .ext:
            let r = lhs.ext.compare(rhs.ext)
            return r == .orderedSame ? lhs.name.localizedStandardCompare(rhs.name) : r
        case .size:
            return compareInt(lhs.size, rhs.size)
        case .time:
            return lhs.modificationDate.compare(rhs.modificationDate)
        case .attr:
            let r = compareInt(attrRank(lhs), attrRank(rhs))
            return r == .orderedSame ? lhs.name.localizedStandardCompare(rhs.name) : r
        }
    }

    private static func attrRank(_ e: FileEntry) -> Int64 {
        var rank: Int64 = 0
        if e.behavesAsDirectory { rank |= 1 << 2 }
        if e.isSymlink { rank |= 1 << 1 }
        if e.isHidden { rank |= 1 << 0 }
        return rank
    }

    private static func compareInt(_ a: Int64, _ b: Int64) -> ComparisonResult {
        a == b ? .orderedSame : (a < b ? .orderedAscending : .orderedDescending)
    }
}
