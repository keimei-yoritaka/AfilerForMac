import Foundation

public enum ByteFormat {

    public static func format(_ bytes: Int64, style: SizeStyle) -> String {
        style == .human ? short(bytes) : raw(bytes)
    }

    /// 桁区切りの実バイト数。細かいサイズを見比べたいときに使う。
    public static func raw(_ bytes: Int64) -> String {
        var digits = String(bytes)
        var index = digits.count - 3
        while index > 0 {
            digits.insert(",", at: digits.index(digits.startIndex, offsetBy: index))
            index -= 3
        }
        return digits
    }

    /// 一覧のサイズ欄用。等幅前提で桁を揃える。
    public static func short(_ bytes: Int64) -> String {
        let units: [(Int64, String)] = [
            (1 << 40, "T"), (1 << 30, "G"), (1 << 20, "M"), (1 << 10, "K"),
        ]
        for (scale, suffix) in units where bytes >= scale {
            let value = Double(bytes) / Double(scale)
            return value < 10
                ? String(format: "%.1f%@", value, suffix)
                : String(format: "%.0f%@", value, suffix)
        }
        return "\(bytes)"
    }
}
