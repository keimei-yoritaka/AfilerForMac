import Testing
@testable import AfxCore

@Suite("カーソルの動かし方")
struct CursorMathTests {

    @Test("普通に 1 つ動く")
    func movesByOne() {
        #expect(CursorMath.wrapped(2, by: 1, count: 5) == 3)
        #expect(CursorMath.wrapped(2, by: -1, count: 5) == 1)
    }

    @Test("末尾で下へ行くと先頭に戻る")
    func wrapsAtTheBottom() {
        #expect(CursorMath.wrapped(4, by: 1, count: 5) == 0)
    }

    @Test("先頭で上へ行くと末尾に飛ぶ")
    func wrapsAtTheTop() {
        // 負の剰余の落とし穴。素直に書くと -1 が返る
        #expect(CursorMath.wrapped(0, by: -1, count: 5) == 4)
    }

    @Test("何周してもはみ出さない")
    func staysInRange() {
        for delta in -20...20 {
            let result = CursorMath.wrapped(3, by: delta, count: 7)
            #expect(result >= 0 && result < 7, "delta \(delta) で \(result)")
        }
    }

    @Test("ページ送りは端で止まる")
    func clampsAtEnds() {
        #expect(CursorMath.clamped(2, by: 10, count: 5) == 4)
        #expect(CursorMath.clamped(2, by: -10, count: 5) == 0)
        #expect(CursorMath.clamped(2, by: 1, count: 5) == 3)
    }

    @Test("項目が無ければ 0")
    func emptyIsZero() {
        #expect(CursorMath.wrapped(0, by: 1, count: 0) == 0)
        #expect(CursorMath.clamped(0, by: 1, count: 0) == 0)
        #expect(CursorMath.wrapped(3, by: -5, count: 0) == 0)
    }

    @Test("1 件だけなら動かない")
    func singleItem() {
        #expect(CursorMath.wrapped(0, by: 1, count: 1) == 0)
        #expect(CursorMath.wrapped(0, by: -1, count: 1) == 0)
    }
}
