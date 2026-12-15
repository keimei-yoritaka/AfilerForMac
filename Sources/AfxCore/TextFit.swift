import Foundation

/// 等幅フォントのグリッドに文字列を収めるための計算。
/// 一覧の行組みと一括リネームのプレビューで共用する。
public enum TextFit {

    /// 中略の印。等幅フォントでは 1 桁で描かれる。
    public static let ellipsis = "…"

    /// 等幅フォント上での概算表示幅。
    public static func width(_ text: String) -> Int {
        text.reduce(0) { $0 + cellWidth($1) }
    }

    /// 1 文字が占める桁数。
    ///
    /// 「ASCII なら 1、それ以外は 2」では足りない。`…`(U+2026) やアクセント付きラテン文字は
    /// ASCII ではないが等幅フォントでは 1 桁で描かれるため、2 と数えると桁がずれる。
    /// 東アジアの全角帯と絵文字だけを 2 桁として扱う。
    public static func cellWidth(_ character: Character) -> Int {
        guard let scalar = character.unicodeScalars.first else { return 0 }
        switch scalar.value {
        case 0x1100...0x115F,       // ハングル字母
             0x2E80...0x303E,       // CJK 部首・記号（… は 0x2026 なので入らない）
             0x3041...0x33FF,       // かな・カタカナ・互換文字
             0x3400...0x4DBF,       // CJK 拡張A
             0x4E00...0x9FFF,       // CJK 統合漢字
             0xA000...0xA4CF,       // イ文字
             0xAC00...0xD7A3,       // ハングル音節
             0xF900...0xFAFF,       // CJK 互換漢字
             0xFE30...0xFE6F,       // CJK 互換形
             0xFF00...0xFF60,       // 全角英数
             0xFFE0...0xFFE6,       // 全角記号
             0x1F300...0x1F64F,     // 絵文字
             0x1F900...0x1F9FF,
             0x20000...0x3FFFD:     // CJK 拡張B以降
            return 2
        default:
            return 1
        }
    }

    /// 表示幅に収まるよう**中央を省略**する。
    ///
    /// 末尾を切ると拡張子が見えなくなり、`report_v3_20260826.txt` のように
    /// 拡張子の手前に版数や日付を置く運用だとその情報も失われる。
    /// そこで **拡張子は必ず残し**、残りを頭 6 : 尻 4 で分けて間を `…` にする。
    ///
    ///     report_final_draft_v3_20260826.txt  →  report_fin…20260826.txt
    public static func truncateMiddle(_ text: String, to limit: Int) -> String {
        guard limit > 0 else { return "" }
        guard width(text) > limit else { return text }
        guard limit > width(ellipsis) else { return ellipsis }

        let available = limit - width(ellipsis)

        let ext = (text as NSString).pathExtension
        let extPart = ext.isEmpty ? "" : "." + ext
        let extWidth = width(extPart)

        // 拡張子だけで埋まってしまうほど狭いなら、末尾だけを見せる
        guard extWidth < available else {
            return ellipsis + tail(text, width: available)
        }

        let remaining = available - extWidth
        let headWidth = max(1, remaining * 3 / 5)
        let tailWidth = remaining - headWidth
        let stem = String(text.dropLast(extPart.count))

        return head(stem, width: headWidth) + ellipsis + tail(stem, width: tailWidth) + extPart
    }

    /// 実際に描かれる幅で測って中央を省略する。
    ///
    /// 等幅フォントでも日本語のグリフは ASCII のちょうど 2 倍幅とは限らない
    /// （フォントフォールバックで別のフォントが使われるため）。
    /// 桁数で数えると CJK が混ざった瞬間に列がずれるので、**実測して詰める**。
    ///
    /// - Parameter measure: その文字列が描かれる幅を返す関数
    public static func truncateMiddle(
        _ text: String,
        fitting limit: CGFloat,
        measure: (String) -> CGFloat
    ) -> String {
        guard limit > 0 else { return "" }
        guard measure(text) > limit else { return text }

        let ext = (text as NSString).pathExtension
        let extPart = ext.isEmpty ? "" : "." + ext
        let stem = Array(text.dropLast(extPart.count))

        /// 語幹を頭 6 : 尻 4 で count 文字だけ残した候補
        func candidate(_ count: Int) -> String {
            guard count < stem.count else { return text }
            let headCount = count * 3 / 5
            let tailCount = count - headCount
            return String(stem.prefix(headCount)) + ellipsis
                + String(stem.suffix(tailCount)) + extPart
        }

        // 拡張子すら入らないほど狭いなら、末尾だけを見せる
        if measure(candidate(0)) > limit {
            var kept: [Character] = []
            for character in text.reversed() {
                let next = String([character] + kept)
                if measure(ellipsis + next) > limit { break }
                kept.insert(character, at: 0)
            }
            return kept.isEmpty ? "" : ellipsis + String(kept)
        }

        // 収まる範囲でいちばん多く残せる文字数を二分探索する
        var low = 0, high = stem.count
        while low < high {
            let mid = (low + high + 1) / 2
            if measure(candidate(mid)) <= limit { low = mid } else { high = mid - 1 }
        }
        return candidate(low)
    }

    /// 表示幅ちょうどになるまで右に空白を足す（全角を 2 桁として数える）
    public static func pad(_ text: String, to limit: Int) -> String {
        text + String(repeating: " ", count: max(0, limit - width(text)))
    }

    /// 表示幅に収めて右詰めにする
    public static func padLeading(_ text: String, to limit: Int) -> String {
        String(repeating: " ", count: max(0, limit - width(text))) + text
    }

    static func head(_ text: String, width limit: Int) -> String {
        var used = 0
        var out = ""
        for character in text {
            let w = cellWidth(character)
            if used + w > limit { break }
            out.append(character)
            used += w
        }
        return out
    }

    static func tail(_ text: String, width limit: Int) -> String {
        var used = 0
        var characters: [Character] = []
        for character in text.reversed() {
            let w = cellWidth(character)
            if used + w > limit { break }
            characters.append(character)
            used += w
        }
        return String(characters.reversed())
    }
}
