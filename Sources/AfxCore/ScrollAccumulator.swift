import CoreGraphics

/// ホイール／トラックパッドの送り量を「何行動かすか」に変える。
///
/// 2 種類の入力が混ざるので、そのままでは扱えない。
///
/// - **マウスのホイール** — 段（デテント）ごとに ±1 前後の「行数」が来る
/// - **トラックパッド** — 指の動きに合わせて 1 ピクセル未満の細かい値が連続で来る
///
/// トラックパッドの側は**端数を持ち越さないと動かない**（1 行に満たない値が
/// 何十回も来て、毎回切り捨てられて 0 のまま）。ここで貯めて、
/// 1 行分たまったときだけ行数として吐き出す。
public struct ScrollAccumulator: Sendable {

    /// ホイールを 1 段回したときに送る行数。
    /// 1 行だと一覧では遅すぎるので、少し増やしてある。
    public static let linesPerDetent: CGFloat = 3

    /// まだ 1 行に満たない残り（トラックパッド用）
    private var residue: CGFloat = 0
    /// 直前が細かい入力だったか。種類が変わったら残りは捨てる
    private var wasPrecise = false

    public init() {}

    /// - Parameters:
    ///   - delta: `NSEvent.scrollingDeltaY`。**正なら「先頭側を見る」向き**
    ///   - rowHeight: 一覧 1 行の高さ
    ///   - isPrecise: `NSEvent.hasPreciseScrollingDeltas`
    /// - Returns: 動かす行数（正なら先頭側へ）。まだ足りなければ 0
    public mutating func lines(
        for delta: CGFloat, rowHeight: CGFloat, isPrecise: Bool
    ) -> Int {
        guard rowHeight > 0, delta != 0 else { return 0 }

        if isPrecise != wasPrecise {
            residue = 0
            wasPrecise = isPrecise
        }

        guard isPrecise else {
            // 段ごとに行数が来る。丸めて 0 になっても、回した以上は 1 行は動かす
            let moved = (delta * Self.linesPerDetent).rounded(.toNearestOrAwayFromZero)
            return moved == 0 ? (delta > 0 ? 1 : -1) : Int(moved)
        }

        residue += delta
        let moved = (residue / rowHeight).rounded(.towardZero)
        residue -= moved * rowHeight
        return Int(moved)
    }

    /// 一覧が入れ替わったときなど、貯めた端数を捨てる
    public mutating func reset() { residue = 0 }
}
