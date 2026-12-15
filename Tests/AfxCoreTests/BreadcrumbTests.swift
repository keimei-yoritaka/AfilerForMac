import CoreGraphics
import Foundation
import Testing
@testable import AfxCore

@Suite("パンくずの割り方")
struct BreadcrumbTests {

    /// 1 文字 = 10pt の等幅として測る
    private func measure(_ text: String) -> CGFloat { CGFloat(text.count) * 10 }

    @Test("パスを区切りに割る")
    func splitsPath() {
        let segments = Breadcrumb.segments(for: "/Users/you/Downloads")
        #expect(segments.map(\.label) == ["/", "Users", "you", "Downloads"])
        #expect(segments.map(\.path)
            == ["/", "/Users", "/Users/you", "/Users/you/Downloads"])
        #expect(segments.allSatisfy { !$0.isEllipsis })
    }

    @Test("ルートだけならルート 1 つ")
    func rootOnly() {
        #expect(Breadcrumb.segments(for: "/").map(\.label) == ["/"])
    }

    @Test("末尾の / があっても増えない")
    func trailingSlash() {
        #expect(Breadcrumb.segments(for: "/tmp/x/").map(\.label) == ["/", "tmp", "x"])
    }

    @Test("名前は NFC に正規化される")
    func normalizesNames() {
        // NFD の「が」
        let segments = Breadcrumb.segments(for: "/tmp/\u{304B}\u{3099}")
        #expect(segments.last?.label == "が")
    }

    @Test("入るならそのまま全部出す")
    func fitsWholePath() {
        let segments = Breadcrumb.segments(for: "/Users/you")
        let fitted = Breadcrumb.fit(segments, width: 10_000, measure: measure)
        #expect(fitted == segments)
    }

    @Test("入らないときは前から畳んで、いま居る場所は必ず残す")
    func dropsFromTheFront() {
        let segments = Breadcrumb.segments(for: "/aaaa/bbbb/cccc/dddd/eeee")
        let fitted = Breadcrumb.fit(segments, width: 300, measure: measure)

        #expect(fitted.first?.label == "/")
        #expect(fitted.contains { $0.isEllipsis })
        // いま居る場所（末尾）は消えない
        #expect(fitted.last?.label == "eeee")
        #expect(fitted.last?.path == "/aaaa/bbbb/cccc/dddd/eeee")
        // 全部よりは短くなっている
        #expect(fitted.count < segments.count)
    }

    @Test("極端に狭ければ、いま居る場所だけを出す")
    func keepsOnlyTheCurrentFolder() {
        let segments = Breadcrumb.segments(for: "/aaaa/bbbb/cccc/dddd/eeeeeeeeee")
        let fitted = Breadcrumb.fit(segments, width: 20, measure: measure)
        #expect(fitted.count == 1)
        #expect(fitted[0].label == "eeeeeeeeee")
    }

    @Test("幅が 0 でも落ちない")
    func zeroWidth() {
        let segments = Breadcrumb.segments(for: "/tmp/x")
        #expect(Breadcrumb.fit(segments, width: 0, measure: measure).count == 1)
        #expect(Breadcrumb.fit([], width: 100, measure: measure).isEmpty)
    }

    @Test("省略記号の区切りには行き先が無い")
    func ellipsisHasNoDestination() {
        let segments = Breadcrumb.segments(for: "/aaaa/bbbb/cccc/dddd/eeee")
        let fitted = Breadcrumb.fit(segments, width: 300, measure: measure)
        for segment in fitted where segment.isEllipsis {
            #expect(segment.path.isEmpty, "省略記号を押しても飛べてはいけない")
        }
    }

    @Test("書庫の中のパスも同じ割り方でよい")
    func archivePath() {
        let segments = Breadcrumb.segments(for: "/tmp/a.zip/src/sub")
        #expect(segments.map(\.label) == ["/", "tmp", "a.zip", "src", "sub"])
    }
}
