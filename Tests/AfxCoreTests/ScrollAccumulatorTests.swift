import CoreGraphics
import Testing
@testable import AfxCore

@Suite("ホイールの送り量")
struct ScrollAccumulatorTests {

    private let rowHeight: CGFloat = 17

    // MARK: - マウスのホイール（段ごと）

    @Test("1 段で数行動く")
    func oneDetentMovesSeveralLines() {
        var acc = ScrollAccumulator()
        #expect(acc.lines(for: 1, rowHeight: rowHeight, isPrecise: false) == 3)
    }

    @Test("向きが保たれる")
    func directionIsKept() {
        var acc = ScrollAccumulator()
        #expect(acc.lines(for: 1, rowHeight: rowHeight, isPrecise: false) > 0)
        #expect(acc.lines(for: -1, rowHeight: rowHeight, isPrecise: false) < 0)
    }

    @Test("ごく小さい値でも 1 行は動く")
    func tinyDetentStillMoves() {
        // 丸めて 0 になっても、回した以上は反応しないと「効かない」と感じる
        var acc = ScrollAccumulator()
        #expect(acc.lines(for: 0.1, rowHeight: rowHeight, isPrecise: false) == 1)
        #expect(acc.lines(for: -0.1, rowHeight: rowHeight, isPrecise: false) == -1)
    }

    // MARK: - トラックパッド（細かい値）

    @Test("1 行に満たない値は貯まるまで動かない")
    func smallPreciseDeltasAccumulate() {
        var acc = ScrollAccumulator()
        // 5pt ずつでは 17pt の 1 行に届かない
        #expect(acc.lines(for: 5, rowHeight: rowHeight, isPrecise: true) == 0)
        #expect(acc.lines(for: 5, rowHeight: rowHeight, isPrecise: true) == 0)
        #expect(acc.lines(for: 5, rowHeight: rowHeight, isPrecise: true) == 0)  // 合計 15pt
        // 4 回目で 20pt。ここで初めて 1 行動く
        #expect(acc.lines(for: 5, rowHeight: rowHeight, isPrecise: true) == 1)
    }

    @Test("端数は持ち越される")
    func residueCarriesOver() {
        var acc = ScrollAccumulator()
        // 20pt = 1 行と 3pt
        #expect(acc.lines(for: 20, rowHeight: rowHeight, isPrecise: true) == 1)
        // 残り 3pt に 14pt を足して 17pt = ちょうど 1 行
        #expect(acc.lines(for: 14, rowHeight: rowHeight, isPrecise: true) == 1)
    }

    @Test("一気に動かせば複数行進む")
    func largePreciseDelta() {
        var acc = ScrollAccumulator()
        #expect(acc.lines(for: rowHeight * 4, rowHeight: rowHeight, isPrecise: true) == 4)
    }

    @Test("逆向きでも端数が正しく効く")
    func negativeResidue() {
        var acc = ScrollAccumulator()
        #expect(acc.lines(for: -5, rowHeight: rowHeight, isPrecise: true) == 0)
        #expect(acc.lines(for: -5, rowHeight: rowHeight, isPrecise: true) == 0)
        #expect(acc.lines(for: -10, rowHeight: rowHeight, isPrecise: true) == -1)
    }

    @Test("入力の種類が変わったら端数を捨てる")
    func switchingInputKindClearsResidue() {
        var acc = ScrollAccumulator()
        _ = acc.lines(for: 15, rowHeight: rowHeight, isPrecise: true)   // 15pt 貯まる
        _ = acc.lines(for: 1, rowHeight: rowHeight, isPrecise: false)   // ホイールに切り替え
        // 貯めた 15pt が残っていると、次の 5pt で不意に 1 行飛ぶ
        #expect(acc.lines(for: 5, rowHeight: rowHeight, isPrecise: true) == 0)
    }

    // MARK: - 端

    @Test("動かしていなければ 0")
    func zeroDelta() {
        var acc = ScrollAccumulator()
        #expect(acc.lines(for: 0, rowHeight: rowHeight, isPrecise: true) == 0)
        #expect(acc.lines(for: 0, rowHeight: rowHeight, isPrecise: false) == 0)
    }

    @Test("行の高さが 0 でも落ちない")
    func zeroRowHeight() {
        var acc = ScrollAccumulator()
        #expect(acc.lines(for: 100, rowHeight: 0, isPrecise: true) == 0)
        #expect(acc.lines(for: 100, rowHeight: 0, isPrecise: false) == 0)
    }

    @Test("reset で端数が消える")
    func resetClearsResidue() {
        var acc = ScrollAccumulator()
        _ = acc.lines(for: 16, rowHeight: rowHeight, isPrecise: true)
        acc.reset()
        #expect(acc.lines(for: 5, rowHeight: rowHeight, isPrecise: true) == 0)
    }
}
