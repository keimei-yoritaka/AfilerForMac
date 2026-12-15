import Testing
@testable import AfxCore

@Suite("メニューのショートカット")
struct MenuShortcutTests {

    @Test("先頭は 0 から始まる")
    func startsAtZero() {
        #expect(MenuShortcut.character(at: 0) == "0")
        #expect(MenuShortcut.character(at: 1) == "1")
        #expect(MenuShortcut.character(at: 9) == "9")
    }

    @Test("振るのは先頭 10 行だけ")
    func onlyTheFirstTenRows() {
        #expect(MenuShortcut.characters.count == 10)
        #expect(MenuShortcut.character(at: 10) == nil)
        #expect(MenuShortcut.character(at: 1000) == nil)
        #expect(MenuShortcut.character(at: -1) == nil)
    }

    @Test("アルファベットは使わない")
    func lettersAreNotUsed() {
        #expect(!MenuShortcut.characters.contains("a"))
        #expect(MenuShortcut.index(of: "a") == nil)
        #expect(MenuShortcut.index(of: "A") == nil)
    }

    @Test("押された文字から行が引ける")
    func lookupByCharacter() {
        #expect(MenuShortcut.index(of: "0") == 0)
        #expect(MenuShortcut.index(of: "5") == 5)
        #expect(MenuShortcut.index(of: "9") == 9)
    }

    @Test("関係ない文字は引けない")
    func unknownCharacter() {
        #expect(MenuShortcut.index(of: "-") == nil)
        #expect(MenuShortcut.index(of: "あ") == nil)
    }

    @Test("振った文字から元の行に戻れる")
    func roundTrip() throws {
        for index in 0..<MenuShortcut.characters.count {
            let character = try #require(MenuShortcut.character(at: index))
            #expect(MenuShortcut.index(of: character) == index)
        }
    }
}
