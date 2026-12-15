import CoreGraphics
import Testing
@testable import AfxCore

@Suite("スクロールバーの寸法")
struct ScrollBarTests {

    private let track: CGFloat = 400

    @Test("全部見えているなら出さない")
    func noBarWhenEverythingFits() {
        #expect(ScrollBar.metrics(
            topIndex: 0, visibleCount: 30, totalCount: 30, trackLength: track) == nil)
        #expect(ScrollBar.metrics(
            topIndex: 0, visibleCount: 30, totalCount: 10, trackLength: track) == nil)
    }

    @Test("つまみの長さは見えている割合")
    func knobLengthFollowsTheRatio() throws {
        // 100 件中 25 件が見えている → 軌道の 1/4
        let m = try #require(ScrollBar.metrics(
            topIndex: 0, visibleCount: 25, totalCount: 100, trackLength: track))
        #expect(abs(m.knobLength - 100) < 0.01)
    }

    @Test("先頭にいるときは一番上")
    func atTop() throws {
        let m = try #require(ScrollBar.metrics(
            topIndex: 0, visibleCount: 25, totalCount: 100, trackLength: track))
        #expect(m.knobOffset == 0)
    }

    @Test("末尾まで送るとつまみも一番下に着く")
    func atBottom() throws {
        let m = try #require(ScrollBar.metrics(
            topIndex: 75, visibleCount: 25, totalCount: 100, trackLength: track))
        #expect(abs(m.knobOffset + m.knobLength - track) < 0.01, "下端にぴったり着かない")
    }

    @Test("件数が多くてもつまみが潰れない")
    func knobNeverCollapses() throws {
        // 1 万件中 20 件だと、割合どおりなら 0.8pt になって掴めない
        let m = try #require(ScrollBar.metrics(
            topIndex: 0, visibleCount: 20, totalCount: 10_000, trackLength: track))
        #expect(m.knobLength >= ScrollBar.minimumKnobLength)
        #expect(m.knobOffset + m.knobLength <= track + 0.01)
    }

    @Test("どこに送ってもつまみが軌道からはみ出さない")
    func knobStaysInsideTheTrack() throws {
        for top in stride(from: 0, through: 9_980, by: 137) {
            let m = try #require(ScrollBar.metrics(
                topIndex: top, visibleCount: 20, totalCount: 10_000, trackLength: track))
            #expect(m.knobOffset >= 0)
            #expect(m.knobOffset + m.knobLength <= track + 0.01, "top=\(top) ではみ出した")
        }
    }

    @Test("掴んで動かすと元の位置に戻る（往復）")
    func offsetRoundTripsToTopIndex() throws {
        for top in [0, 1, 37, 500, 9_979, 9_980] {
            let m = try #require(ScrollBar.metrics(
                topIndex: top, visibleCount: 20, totalCount: 10_000, trackLength: track))
            let back = ScrollBar.topIndex(
                forKnobOffset: m.knobOffset, visibleCount: 20, totalCount: 10_000,
                trackLength: track)
            // 1px あたり複数件ぶんなので、丸め分のずれは許す
            #expect(abs(back - top) <= 30, "top=\(top) → \(back)")
        }
    }

    @Test("軌道の外へ引っ張っても範囲に収まる")
    func draggingBeyondTheTrackClamps() {
        let low = ScrollBar.topIndex(
            forKnobOffset: -1000, visibleCount: 25, totalCount: 100, trackLength: track)
        let high = ScrollBar.topIndex(
            forKnobOffset: 5000, visibleCount: 25, totalCount: 100, trackLength: track)
        #expect(low == 0)
        #expect(high == 75)
    }

    @Test("おかしな値でも落ちない")
    func degenerateInputs() {
        #expect(ScrollBar.metrics(
            topIndex: 0, visibleCount: 0, totalCount: 100, trackLength: track) == nil)
        #expect(ScrollBar.metrics(
            topIndex: 0, visibleCount: 10, totalCount: 100, trackLength: 0) == nil)
        #expect(ScrollBar.topIndex(
            forKnobOffset: 10, visibleCount: 0, totalCount: 0, trackLength: 0) == 0)
    }
}
