import Testing
@testable import AfxCore

@Suite("配色の読み書き")
struct ThemeTests {

    // MARK: - 色の書式

    @Test("#RRGGBB を読む")
    func parsesSixDigits() throws {
        let color = try #require(ThemeColor(hex: "#FF8000"))
        #expect(abs(color.red - 1.0) < 0.01)
        #expect(abs(color.green - 0.502) < 0.01)
        #expect(color.blue == 0)
        #expect(color.alpha == 1)
    }

    @Test("#RRGGBBAA で透明度も指定できる")
    func parsesAlpha() throws {
        let color = try #require(ThemeColor(hex: "#00000080"))
        #expect(abs(color.alpha - 0.502) < 0.01)
    }

    @Test("#RGB の略記も読む")
    func parsesShortForm() throws {
        let short = try #require(ThemeColor(hex: "#F80"))
        let long = try #require(ThemeColor(hex: "#FF8800"))
        #expect(short == long)
    }

    @Test("# は省略できる")
    func hashIsOptional() {
        #expect(ThemeColor(hex: "FF8000") == ThemeColor(hex: "#FF8000"))
    }

    @Test("おかしな値は読まない")
    func rejectsGarbage() {
        #expect(ThemeColor(hex: "") == nil)
        #expect(ThemeColor(hex: "#12345") == nil)
        #expect(ThemeColor(hex: "#GGGGGG") == nil)
        #expect(ThemeColor(hex: "みどり") == nil)
    }

    @Test("書き戻すと同じ形になる")
    func hexRoundTrips() throws {
        for text in ["#FF8000", "#000000", "#FFFFFF", "#1E1E1E"] {
            let color = try #require(ThemeColor(hex: text))
            #expect(color.hex == text)
        }
        // 透明度があるときだけ 8 桁
        let translucent = try #require(ThemeColor(hex: "#11223344"))
        #expect(translucent.hex == "#11223344")
    }

    // MARK: - ファイル

    @Test("明るさごとに読み分ける")
    func readsPerAppearance() {
        let theme = Theme.parse("""
            [light]
            text.file = #000000
            [dark]
            text.file = #FFFFFF
            """)
        #expect(theme.color(.textFile, .light) == ThemeColor(hex: "#000000"))
        #expect(theme.color(.textFile, .dark) == ThemeColor(hex: "#FFFFFF"))
    }

    @Test("書かなかった色は指定なしのまま")
    func unsetStaysNil() {
        let theme = Theme.parse("[light]\ntext.file = #000000\n")
        #expect(theme.color(.bgList, .light) == nil)
        #expect(theme.color(.textFile, .dark) == nil, "ライトの指定がダークに漏れてはいけない")
    }

    @Test("行頭の # だけがコメント")
    func onlyLeadingHashIsAComment() {
        // 色の値そのものが # で始まるので、途中で切ると値が消える
        let theme = Theme.parse("""
            # これはコメント
            [light]
            bg.list = #1E1E1E
            """)
        #expect(theme.color(.bgList, .light) == ThemeColor(hex: "#1E1E1E"))
    }

    @Test("default と書いたら指定なしに戻る")
    func defaultClearsTheSlot() {
        let theme = Theme.parse("""
            [light]
            text.file = #123456
            text.file = default
            """)
        #expect(theme.color(.textFile, .light) == nil)
    }

    @Test("知らないキーと壊れた値は黙って飛ばす")
    func skipsUnknownAndBroken() {
        let theme = Theme.parse("""
            [light]
            text.nowhere = #000000
            text.file = にじいろ
            bg.list = #ABCDEF
            """)
        #expect(theme.color(.textFile, .light) == nil)
        #expect(theme.color(.bgList, .light) == ThemeColor(hex: "#ABCDEF"))
    }

    @Test("節が無ければライト扱い")
    func defaultsToLightSection() {
        let theme = Theme.parse("text.file = #010203\n")
        #expect(theme.color(.textFile, .light) == ThemeColor(hex: "#010203"))
    }

    @Test("書き出して読み戻すと一致する")
    func roundTripsThroughFile() {
        var theme = Theme()
        theme.set(ThemeColor(hex: "#102030"), for: .textFile, .light)
        theme.set(ThemeColor(hex: "#405060"), for: .bgList, .dark)
        theme.set(ThemeColor(hex: "#7080908F"), for: .bgMarked, .dark)

        let readBack = Theme.parse(theme.serialized())
        #expect(readBack == theme)
    }

    @Test("書き出しには指定できる項目が全部並ぶ")
    func serializationListsEverySlot() {
        let text = Theme().serialized()
        for slot in ThemeSlot.allCases {
            #expect(text.contains(slot.rawValue), "\(slot.rawValue) が書き出しに無い")
        }
        #expect(text.contains("[light]"))
        #expect(text.contains("[dark]"))
    }

    @Test("空の配色は空と分かる")
    func emptyIsEmpty() {
        #expect(Theme().isEmpty)
        var theme = Theme()
        theme.set(ThemeColor(hex: "#000000"), for: .accent, .dark)
        #expect(!theme.isEmpty)
    }

    @Test("スロットは重複せず、全部どれかの分類に入る")
    func slotsAreWellFormed() {
        let keys = Set(ThemeSlot.allCases.map(\.rawValue))
        #expect(keys.count == ThemeSlot.allCases.count, "キーが重複している")
        for slot in ThemeSlot.allCases {
            #expect(!slot.label.isEmpty, "\(slot.rawValue) に名前が無い")
        }
        // 分類ごとに 1 つ以上ある
        for group in ThemeSlot.Group.allCases {
            #expect(ThemeSlot.allCases.contains { $0.group == group })
        }
    }
}

@Suite("ダークの既定色（Marta 由来）")
struct ThemeDefaultsTests {

    /// `ThemeStore.martaDark` と同じ表。AppKit を使わずに形だけ確かめる。
    /// 実測値そのものは `Reference/MartaScreenShot.png` から採ったもの。
    private let martaDark: [ThemeSlot: String] = [
        .textFile: "#D5D9DB", .textDirectory: "#D5D9DB", .textDimmed: "#9A9B9B",
        .textCursor: "#FFFFFF", .textPath: "#B7BBBF", .textColumnLabel: "#B7BBBF",
        .textStatus: "#B7BBBF", .textMessage: "#B7BBBF",
        .bgList: "#2E3942", .bgListAlternate: "#323B46", .bgCursorActive: "#386FBF",
        .bgCursorInactive: "#454D58", .bgPathActive: "#386FBF4D", .bgPathInactive: "#323B46",
        .bgColumnLabel: "#323B46", .bgStatus: "#252C35", .bgMessage: "#252C35",
        .lineSeparator: "#454D58", .accent: "#386FBF",
    ]

    @Test("既定色はすべて読める書式になっている")
    func everyDefaultParses() {
        for (slot, hex) in martaDark {
            #expect(ThemeColor(hex: hex) != nil, "\(slot.rawValue) の \(hex) が読めない")
        }
    }

    @Test("地と文字が同じ色になっていない")
    func foregroundDiffersFromBackground() throws {
        let list = try #require(ThemeColor(hex: martaDark[.bgList]!))
        for slot in [ThemeSlot.textFile, .textDirectory, .textDimmed] {
            let text = try #require(ThemeColor(hex: martaDark[slot]!))
            let distance = abs(text.red - list.red) + abs(text.green - list.green)
                + abs(text.blue - list.blue)
            #expect(distance > 0.3, "\(slot.rawValue) が一覧の地と近すぎる")
        }
    }

    @Test("縞の 2 色は違うが、離れすぎてもいない")
    func stripesAreSubtle() throws {
        let base = try #require(ThemeColor(hex: martaDark[.bgList]!))
        let alternate = try #require(ThemeColor(hex: martaDark[.bgListAlternate]!))
        #expect(base != alternate, "縞が同じ色では意味がない")
        let distance = abs(base.red - alternate.red) + abs(base.green - alternate.green)
            + abs(base.blue - alternate.blue)
        #expect(distance < 0.2, "縞の差が強すぎる（目が疲れる）")
    }

    @Test("アクティブと非アクティブのカーソル行が見分けられる")
    func cursorStatesDiffer() throws {
        let active = try #require(ThemeColor(hex: martaDark[.bgCursorActive]!))
        let inactive = try #require(ThemeColor(hex: martaDark[.bgCursorInactive]!))
        #expect(active != inactive)
    }

    @Test("bg.marked は既定を指定していない")
    func markedStaysSemantic() {
        // Marta の画面にマーク行が無く採れないため。標準の緑のまま
        #expect(martaDark[.bgMarked] == nil)
    }
}
