import CoreGraphics

/// スクロールバーのつまみの位置と長さ。
public struct ScrollBarMetrics: Sendable, Equatable {
    /// 軌道の上端からの距離
    public let knobOffset: CGFloat
    public let knobLength: CGFloat
}

/// スクロールバーの寸法を出す。
///
/// 「見えている割合」をそのまま長さにすると、**項目が数千件あるとつまみが
/// 1px 以下になって掴めない**。下限を設けたうえで、残りの余白で位置を割り振る。
public enum ScrollBar {

    /// つまみの最短の長さ。これ以下だと掴めない
    public static let minimumKnobLength: CGFloat = 24

    /// - Parameters:
    ///   - topIndex: いま先頭に見えている項目の番号
    ///   - visibleCount: 一度に見える件数
    ///   - totalCount: 全体の件数
    ///   - trackLength: 軌道の長さ
    /// - Returns: 送る余地が無ければ nil（スクロールバーを出さない）
    public static func metrics(
        topIndex: Int, visibleCount: Int, totalCount: Int, trackLength: CGFloat
    ) -> ScrollBarMetrics? {
        guard totalCount > visibleCount, visibleCount > 0, trackLength > 0 else { return nil }

        let ratio = CGFloat(visibleCount) / CGFloat(totalCount)
        let knobLength = min(trackLength, max(minimumKnobLength, trackLength * ratio))

        let maxTop = CGFloat(totalCount - visibleCount)
        let progress = maxTop > 0 ? min(1, max(0, CGFloat(topIndex) / maxTop)) : 0
        let travel = max(0, trackLength - knobLength)
        return ScrollBarMetrics(knobOffset: travel * progress, knobLength: knobLength)
    }

    /// つまみを `knobOffset` まで動かしたとき、先頭に来るべき項目の番号。
    /// `metrics` の逆。掴んで動かしたときに使う。
    public static func topIndex(
        forKnobOffset offset: CGFloat, visibleCount: Int, totalCount: Int, trackLength: CGFloat
    ) -> Int {
        guard totalCount > visibleCount, visibleCount > 0, trackLength > 0 else { return 0 }

        let ratio = CGFloat(visibleCount) / CGFloat(totalCount)
        let knobLength = min(trackLength, max(minimumKnobLength, trackLength * ratio))
        let travel = trackLength - knobLength
        let maxTop = totalCount - visibleCount
        guard travel > 0 else { return 0 }

        let progress = min(1, max(0, offset / travel))
        return min(maxTop, max(0, Int((CGFloat(maxTop) * progress).rounded())))
    }
}
