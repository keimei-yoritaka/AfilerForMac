import CoreGraphics
import Foundation
import Testing
@testable import AfxCore

@Suite("一覧の行組み（中略と桁揃え）")
struct TextFitTests {

    @Test("全角は 2 桁として数える")
    func displayWidth() {
        #expect(TextFit.width("abc") == 3)
        #expect(TextFit.width("あいう") == 6)
        #expect(TextFit.width("a あ") == 4)
        #expect(TextFit.width("") == 0)
    }

    @Test("収まるならそのまま返す")
    func shortNamesArePassedThrough() {
        #expect(TextFit.truncateMiddle("a.txt", to: 20) == "a.txt")
        #expect(TextFit.truncateMiddle("a.txt", to: 5) == "a.txt")
    }

    @Test("末尾ではなく中央を省略する")
    func truncatesInTheMiddle() {
        let name = "report_final_draft_v3_20260826.txt"
        let result = TextFit.truncateMiddle(name, to: 24)

        #expect(TextFit.width(result) <= 24)
        #expect(result.contains("…"))
        // 末尾切り詰めではないこと
        #expect(!result.hasSuffix("…"))
        #expect(result.hasPrefix("report"))
    }

    @Test("拡張子は必ず残る")
    func extensionAlwaysSurvives() {
        let names = [
            "report_final_draft_v3_20260826.txt",
            "とても長い日本語のファイル名をつけた資料.pdf",
            "archive.tar.gz",
            "no_extension_but_a_really_long_name",
        ]
        for name in names {
            for limit in [10, 16, 24, 32] {
                let result = TextFit.truncateMiddle(name, to: limit)
                #expect(TextFit.width(result) <= limit, "\(name) を \(limit) 桁に収められていない")

                let ext = (name as NSString).pathExtension
                if !ext.isEmpty, TextFit.width(name) > limit {
                    #expect(result.hasSuffix("." + ext),
                            "\(name) を \(limit) 桁にしたら拡張子が消えた: \(result)")
                }
            }
        }
    }

    @Test("拡張子の直前（版数や日付）も残りやすい")
    func keepsTheEndOfTheStem() {
        let result = TextFit.truncateMiddle("report_final_draft_v3_20260826.txt", to: 24)
        // 日付の一部が末尾側に残っていること
        #expect(result.contains("826"), "拡張子の手前が丸ごと消えている: \(result)")
    }

    @Test("拡張子だけで埋まるほど狭いときは末尾を見せる")
    func degeneratesToTailWhenTooNarrow() {
        let result = TextFit.truncateMiddle("name.verylongextension", to: 8)
        #expect(TextFit.width(result) <= 8)
        #expect(result.hasPrefix("…"))
    }

    @Test("極端に狭くても落ちない")
    func handlesTinyWidths() {
        #expect(TextFit.truncateMiddle("abcdef.txt", to: 1) == "…")
        #expect(TextFit.truncateMiddle("abcdef.txt", to: 0) == "")
        #expect(TextFit.width(TextFit.truncateMiddle("abcdef.txt", to: 2)) <= 2)
    }

    @Test("日本語のファイル名でも桁があふれない")
    func japaneseNamesFitTheGrid() {
        let name = "会議資料_第3四半期_最終版_20260826.pptx"
        for limit in 6...40 {
            let result = TextFit.truncateMiddle(name, to: limit)
            #expect(TextFit.width(result) <= limit, "\(limit) 桁を超えた: \(result)")
        }
    }

    @Test("パディングは表示幅で揃える")
    func padding() {
        #expect(TextFit.pad("abc", to: 6) == "abc   ")
        // 全角 3 文字 = 6 桁なので、10 桁にするには空白 4 つ
        #expect(TextFit.pad("あいう", to: 10) == "あいう    ")
        // 既に超えていれば足さない
        #expect(TextFit.pad("abcdef", to: 3) == "abcdef")
    }

    @Test("右詰めも表示幅で揃える")
    func leadingPadding() {
        #expect(TextFit.padLeading("12K", to: 6) == "   12K")
        #expect(TextFit.padLeading("<DIR>", to: 5) == "<DIR>")
    }
}

@Suite("実測での中央省略")
struct MeasuredTruncationTests {

    /// 等幅フォントを模した測り方だが、**全角を意図的に 2.0 倍ちょうどにしない**。
    /// 実機でもフォントフォールバックで CJK の送り幅は 2 倍ぴったりにならず、
    /// そのズレが列崩れの原因だったので、テストでも 2.1 倍にしてある。
    private func measure(_ text: String) -> CGFloat {
        text.reduce(0) { $0 + ($1.isASCII ? 1.0 : 2.1) }
    }

    @Test("測った幅を超えない")
    func neverExceedsTheLimit() {
        let names = [
            "report_final_draft_v3_20260826.txt",
            "【ステレオ化】受容予測に伴う収支ざっくり検討めも20210219.xlsx",
            "[OCP] 需要トラフィック推移_20210607_想定シミュレーション.xlsx",
            "Google ドライブ",
        ]
        for name in names {
            for limit in stride(from: 6.0, through: 60.0, by: 2.0) {
                let result = TextFit.truncateMiddle(name, fitting: limit, measure: measure)
                #expect(measure(result) <= limit,
                        "『\(name)』を \(limit) に収められていない: \(result)")
            }
        }
    }

    @Test("拡張子は残る")
    func keepsExtension() {
        let name = "【ステレオ化】受容予測に伴う収支ざっくり検討めも20210219.xlsx"
        let result = TextFit.truncateMiddle(name, fitting: 30, measure: measure)
        #expect(result.hasSuffix(".xlsx"), "拡張子が消えた: \(result)")
        #expect(result.contains("…"))
    }

    @Test("収まるなら手を加えない")
    func passesThroughWhenItFits() {
        #expect(TextFit.truncateMiddle("a.txt", fitting: 100, measure: measure) == "a.txt")
    }

    @Test("拡張子すら入らない幅なら末尾だけ見せる")
    func degenerate() {
        let result = TextFit.truncateMiddle("name.verylongextension", fitting: 6, measure: measure)
        #expect(measure(result) <= 6)
        #expect(result.hasPrefix("…") || result.isEmpty)
    }

    @Test("幅 0 でも落ちない")
    func zeroWidth() {
        #expect(TextFit.truncateMiddle("abc.txt", fitting: 0, measure: measure) == "")
    }
}
