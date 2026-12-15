import Foundation
import Testing
@testable import AfxCommand

@Suite("置換マクロ")
struct MacroExpanderTests {

    private var context: MacroContext {
        MacroContext(
            cursorName: "report.tar.gz",
            selfPath: "/Users/me/src",
            oppositePath: "/Users/me/dst",
            leftPath: "/Users/me/src",
            rightPath: "/Users/me/dst",
            markedNames: ["a.txt", "b c.txt"],
            markedPaths: ["/Users/me/src/a.txt", "/Users/me/src/b c.txt"],
            oppositeMarkedPaths: [],
            supportPath: "/Users/me/Library/Application Support/AfxMac")
    }

    @Test("単体の値はそのまま置き換える")
    func singleValues() throws {
        #expect(try MacroExpander.expand("$F", in: context) == "report.tar.gz")
        #expect(try MacroExpander.expand("$W", in: context) == "report.tar")
        #expect(try MacroExpander.expand("$E", in: context) == "gz")
        #expect(try MacroExpander.expand("$P", in: context) == "/Users/me/src")
        #expect(try MacroExpander.expand("$O", in: context) == "/Users/me/dst")
        #expect(try MacroExpander.expand("$L", in: context) == "/Users/me/src")
        #expect(try MacroExpander.expand("$R", in: context) == "/Users/me/dst")
    }

    @Test("単体の値には引用符を付けない（書き手が付ける前提）")
    func singleValuesAreNotQuoted() throws {
        let result = try MacroExpander.expand("open \"$P/$F\"", in: context)
        #expect(result == "open \"/Users/me/src/report.tar.gz\"")
    }

    @Test("複数値は 1 つずつ引用して並べる")
    func listsAreQuoted() throws {
        let names = try MacroExpander.expand("$MS", in: context)
        #expect(names == "'a.txt' 'b c.txt'", "空白入りのファイル名が壊れる")

        let paths = try MacroExpander.expand("$MF", in: context)
        #expect(paths == "'/Users/me/src/a.txt' '/Users/me/src/b c.txt'")
    }

    @Test("引用符を含む名前も安全に囲う")
    func quotesInsideNames() throws {
        var ctx = context
        ctx.markedNames = ["it's here.txt"]
        let result = try MacroExpander.expand("$MS", in: ctx)
        #expect(result == "'it'\\''s here.txt'")
    }

    @Test("$MO は逆窓にマークが無ければコマンドごと取り消す")
    func uppercaseMOCancels() {
        #expect(throws: MacroExpander.Failure.cancelledByEmptyMark("$MO")) {
            try MacroExpander.expand("diff $MO", in: context)
        }
    }

    @Test("$mO は逆窓にマークが無ければ空文字になる")
    func lowercaseMOIsEmpty() throws {
        #expect(try MacroExpander.expand("diff $mO", in: context) == "diff ")
    }

    @Test("$~ は設定ディレクトリ")
    func supportDirectory() throws {
        #expect(try MacroExpander.expand("&MENU $~/launcher.menu", in: context)
                == "&MENU /Users/me/Library/Application Support/AfxMac/launcher.menu")
    }

    @Test("$V\"NAME\" は環境変数を展開する")
    func environmentVariable() throws {
        setenv("AFXMAC_TEST_VAR", "hello", 1)
        defer { unsetenv("AFXMAC_TEST_VAR") }
        #expect(try MacroExpander.expand("$V\"AFXMAC_TEST_VAR\"", in: context) == "hello")
        // 無い変数は空文字
        #expect(try MacroExpander.expand("[$V\"AFXMAC_NOPE\"]", in: context) == "[]")
    }

    @Test("$$ は $ そのもの")
    func escapedDollar() throws {
        #expect(try MacroExpander.expand("100$$", in: context) == "100$")
    }

    @Test("マクロでない $ や不明なマクロ")
    func unknownMacro() throws {
        #expect(throws: MacroExpander.Failure.self) {
            try MacroExpander.expand("$Z", in: context)
        }
        // 末尾の裸の $ はそのまま残す
        #expect(try MacroExpander.expand("cost$", in: context) == "cost$")
    }

    @Test("$MS を $M と誤って切らない")
    func longestMatchWins() throws {
        let result = try MacroExpander.expand("$MF $F", in: context)
        #expect(result == "'/Users/me/src/a.txt' '/Users/me/src/b c.txt' report.tar.gz")
    }
}

@Suite("内部命令")
struct InternalCommandTests {

    @Test("& で始まらなければ内部命令ではない")
    func externalCommandIsNotInternal() throws {
        #expect(try InternalCommand.parse("open -a Terminal") == nil)
    }

    @Test("引数なしの命令")
    func simpleCommands() throws {
        #expect(try InternalCommand.parse("&NOP") == .nop)
        #expect(try InternalCommand.parse("&COPYHIS") == .copyToHistory)
        #expect(try InternalCommand.parse("&MOVEHIS") == .moveToHistory)
    }

    @Test("小文字でも受ける")
    func caseInsensitive() throws {
        #expect(try InternalCommand.parse("&nop") == .nop)
        #expect(try InternalCommand.parse("&menu /tmp/x.menu") == .menu(path: "/tmp/x.menu"))
    }

    @Test("COPYTO / MOVETO と対話指定の !")
    func copyAndMove() throws {
        #expect(try InternalCommand.parse("&COPYTO \"$O\"") == .copyTo(destination: .path("$O")))
        #expect(try InternalCommand.parse("&MOVETO /tmp") == .moveTo(destination: .path("/tmp")))
        #expect(try InternalCommand.parse("&COPYTO !") == .copyTo(destination: .ask))
    }

    @Test("EACH のスイッチを読む")
    func eachSwitches() throws {
        let command = try InternalCommand.parse("&EACH -O sips -s format png \"$P/$F\"")
        #expect(command == .each(switches: [.opposite],
                                 command: "sips -s format png \"$P/$F\"",
                                 waitsForExit: true))

        let both = try InternalCommand.parse("&EACH -LR convert \"$P/$F\"")
        #expect(both == .each(switches: [.left, .right], command: "convert \"$P/$F\"", waitsForExit: true))
    }

    @Test("スイッチ無しの EACH と、完了待ちなしの EACHNW")
    func eachVariants() throws {
        #expect(try InternalCommand.parse("&EACH echo hi")
                == .each(switches: [], command: "echo hi", waitsForExit: true))
        #expect(try InternalCommand.parse("&EACHNW echo hi")
                == .each(switches: [], command: "echo hi", waitsForExit: false))
    }

    @Test("引数が足りない・知らない命令はエラー")
    func errors() {
        #expect(throws: InternalCommand.ParseError.missingArgument("&MENU")) {
            try InternalCommand.parse("&MENU")
        }
        #expect(throws: InternalCommand.ParseError.unknown("&NOSUCH")) {
            try InternalCommand.parse("&NOSUCH x")
        }
    }
}

@Suite("メニューファイル")
struct MenuFileTests {

    @Test("見出しと項目を読む")
    func basic() {
        let result = MenuFile.parse("""
            afx コピーメニュー
            "C 逆窓にコピー"   &COPYTO "$O"
            "エディタで開く"    open -a TextEdit "$P/$F"
            """)
        #expect(result.issues.isEmpty)
        #expect(result.menu.title == "コピーメニュー")
        #expect(result.menu.items.count == 2)
        #expect(result.menu.items[0].label == "C 逆窓にコピー")
        #expect(result.menu.items[0].action == "&COPYTO \"$O\"")
        #expect(result.menu.items[1].action == "open -a TextEdit \"$P/$F\"")
    }

    @Test("先頭 1 文字が選択キーになる")
    func keyIsFirstCharacter() {
        let result = MenuFile.parse("""
            afx x
            "Terminal を開く" open -a Terminal
            """)
        #expect(result.menu.items[0].key == "t")
    }

    @Test("; はコメント。;L= ;R= は隣のメニュー")
    func commentsAndNeighbours() {
        let result = MenuFile.parse("""
            afx ランチャ
            ;これはコメント
            "a" &NOP
            ;L="前.menu"
            ;R="次.menu"
            """)
        #expect(result.issues.isEmpty)
        #expect(result.menu.items.count == 1)
        #expect(result.menu.leftMenu == "前.menu")
        #expect(result.menu.rightMenu == "次.menu")
    }

    @Test("壊れた行は報告し、他の行は生かす")
    func reportsIssues() {
        let result = MenuFile.parse("""
            afx x
            引用符がない行
            "閉じていない
            "命令がない"
            "ちゃんとした行" &NOP
            """)
        #expect(result.issues.count == 3)
        #expect(result.menu.items.map(\.label) == ["ちゃんとした行"])
    }

    @Test("見出しが無くても読み進める")
    func missingHeader() {
        let result = MenuFile.parse("""
            "a" &NOP
            """)
        #expect(result.issues.count == 1)
        #expect(result.menu.items.count == 1)
    }
}
