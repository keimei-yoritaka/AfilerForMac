import CoreGraphics
import Testing
@testable import AfxCore

@Suite("一覧の桁割り")
struct ListLayoutTests {

    /// 12pt の等幅フォントでおよそこのくらい
    private let cell: CGFloat = 7

    @Test("広いときは名前・サイズ・日時の 3 つが出る")
    func wideEnoughForEverything() {
        let layout = ListLayout.columns(count: 1, totalWidth: 600, cell: cell)
        let column = try! #require(layout.first)
        #expect(column.showsSize)
        #expect(column.showsDate)
        #expect(column.nameWidth > cell * ListLayout.minimumNameCells)
    }

    @Test("欄が左から 名前 → サイズ → 日時 の順に並ぶ")
    func fieldsAreInOrder() {
        let column = ListLayout.columns(count: 1, totalWidth: 600, cell: cell)[0]
        #expect(column.markX < column.nameX)
        #expect(column.nameX + column.nameWidth <= column.sizeLeft)
        #expect(column.sizeLeft < column.sizeRight)
        #expect(column.sizeRight <= column.dateX)
        // 日時は列の右端に収まる
        #expect(column.dateX + column.dateWidth <= column.width)
    }

    @Test("狭くなったらまず日時を諦める")
    func dropsDateFirst() {
        // 名前 8 桁 + サイズ 9 桁 + 隙間は残るが、日時 14 桁は入らない幅
        let column = ListLayout.columns(count: 1, totalWidth: cell * 24, cell: cell)[0]
        #expect(!column.showsDate)
        #expect(column.showsSize)
        #expect(column.nameWidth >= cell)
    }

    @Test("もっと狭ければサイズも諦めて名前を残す")
    func dropsSizeNext() {
        let column = ListLayout.columns(count: 1, totalWidth: cell * 14, cell: cell)[0]
        #expect(!column.showsDate)
        #expect(!column.showsSize)
        #expect(column.nameWidth >= cell)
    }

    @Test("極端に狭くても名前の幅が 0 や負にならない")
    func nameNeverCollapses() {
        for width in stride(from: CGFloat(1), through: 200, by: 7) {
            let column = ListLayout.columns(count: 1, totalWidth: width, cell: cell)[0]
            #expect(column.nameWidth >= cell, "幅 \(width) で名前が潰れた")
        }
    }

    @Test("分割表示は等幅で、列が重ならない", arguments: [2, 3])
    func splitColumns(count: Int) {
        let total: CGFloat = 1200
        let layout = ListLayout.columns(count: count, totalWidth: total, cell: cell)
        #expect(layout.count == count)

        for (index, column) in layout.enumerated() {
            #expect(column.width == total / CGFloat(count))
            #expect(column.originX == column.width * CGFloat(index))
            // 前の列の右端を踏み越えない
            if index > 0 {
                let previous = layout[index - 1]
                #expect(previous.dateX + previous.dateWidth <= column.originX)
            }
        }
    }

    @Test("列数が 0 以下でも 1 列として扱う")
    func clampsColumnCount() {
        #expect(ListLayout.columns(count: 0, totalWidth: 600, cell: cell).count == 1)
        #expect(ListLayout.columns(count: -3, totalWidth: 600, cell: cell).count == 1)
    }

    @Test("ラベル行の縦罫線は欄と欄の間に来る")
    func boundariesSitBetweenFields() {
        let column = ListLayout.columns(count: 1, totalWidth: 600, cell: cell)[0]
        #expect(column.nameSizeBoundary > column.nameX + column.nameWidth)
        #expect(column.nameSizeBoundary <= column.sizeLeft)
        #expect(column.sizeDateBoundary >= column.sizeRight)
        #expect(column.sizeDateBoundary <= column.dateX)
    }
}
