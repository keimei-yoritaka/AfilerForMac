import Foundation

/// 左右のディレクトリを同名で突き合わせる（あふw の `W` 同名ファイル比較マーク）。
///
/// 「どちらを更新すべきか」を目で見て判断するための道具なので、
/// 中身のハッシュまでは取らず、**サイズと更新日時**で判定する。
public enum DirectoryCompare {

    public enum Difference: Sendable, Hashable {
        /// 相手側に無い
        case onlyHere
        /// 相手より新しい
        case newer
        /// 相手より古い
        case older
        /// 日時は同じだがサイズが違う
        case sizeDiffers
        case same

        /// 「こちらを持っていく必要がある」もの
        public var needsAttention: Bool { self != .same && self != .older }
    }

    /// - Returns: 名前 → 判定
    public static func compare(_ here: [FileEntry], with there: [FileEntry]) -> [String: Difference] {
        var opposite: [String: FileEntry] = [:]
        for entry in there where !entry.isParent {
            opposite[entry.name] = entry
        }

        var result: [String: Difference] = [:]
        for entry in here where !entry.isParent {
            guard let other = opposite[entry.name] else {
                result[entry.name] = .onlyHere
                continue
            }
            // ディレクトリは中身まで見ない。名前が両方にあれば同じ扱い。
            if entry.behavesAsDirectory || other.behavesAsDirectory {
                result[entry.name] = .same
                continue
            }
            // 秒未満の差はファイルシステムによって出るので丸めて比べる
            let lhs = entry.modificationDate.timeIntervalSince1970.rounded()
            let rhs = other.modificationDate.timeIntervalSince1970.rounded()
            if lhs > rhs {
                result[entry.name] = .newer
            } else if lhs < rhs {
                result[entry.name] = .older
            } else {
                result[entry.name] = entry.size == other.size ? .same : .sizeDiffers
            }
        }
        return result
    }
}
