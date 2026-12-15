import Testing
@testable import AfxCommand

@Suite("keymap.conf のパース")
struct KeymapParserTests {

    @Test("セクションとコマンド割り当て")
    func basicParsing() throws {
        let result = KeymapParser.parse("""
            # コメント行
            [filer]
            Up    = cursor.up
            c-s-x = sort.nameAsc
            """)
        #expect(result.issues.isEmpty)
        #expect(result.keyMap.binding(for: try KeyChord.parse("Up"), in: .filer) == .command(.cursorUp))
        #expect(result.keyMap.binding(for: try KeyChord.parse("c-s-x"), in: .filer) == .command(.sortNameAsc))
        #expect(result.keyMap.binding(for: try KeyChord.parse("j"), in: .filer) == nil)
    }

    @Test("知らないモードの節は無視して報告する")
    func unknownModeIsReported() throws {
        // 内蔵ビューアを作らないと決めたので text / image モードは存在しない
        let result = KeymapParser.parse("""
            [text]
            j = cursor.down
            [filer]
            Up = cursor.up
            """)
        #expect(result.issues.count == 1)
        #expect(result.keyMap.binding(for: try KeyChord.parse("Up"), in: .filer) == .command(.cursorUp))
    }

    @Test("キー自体が = でも読める")
    func equalsAsAKey() throws {
        let result = KeymapParser.parse("""
            [filer]
            c-= = font.larger
            c-- = font.smaller
            """)
        #expect(result.issues.isEmpty, "\(result.issues)")
        #expect(result.keyMap.binding(for: try KeyChord.parse("c-="), in: .filer)
                == .command(.fontLarger))
        #expect(result.keyMap.binding(for: try KeyChord.parse("c--"), in: .filer)
                == .command(.fontSmaller))
    }

    @Test("右辺に = が入っていても切らない")
    func equalsInsideTheValue() throws {
        let result = KeymapParser.parse("""
            [filer]
            F9 = convert --format=png "$P/$F"
            """)
        #expect(result.keyMap.binding(for: try KeyChord.parse("F9"), in: .filer)
                == .macro("convert --format=png \"$P/$F\""))
    }

    @Test("空白なしで書いても読める")
    func noSpacesAroundEquals() throws {
        let result = KeymapParser.parse("""
            [filer]
            Up=cursor.up
            """)
        #expect(result.keyMap.binding(for: try KeyChord.parse("Up"), in: .filer)
                == .command(.cursorUp))
    }

    @Test("@prefix 宣言と 2 ストローク")
    func prefixDeclaration() throws {
        let result = KeymapParser.parse("""
            [filer]
            S   = @prefix sort
            S S = sort.size
            S T = sort.time
            """)
        #expect(result.issues.isEmpty)
        #expect(result.keyMap.binding(for: try KeyChord.parse("s"), in: .filer) == .prefix("sort"))
        #expect(result.keyMap.binding(for: try KeyChord.parse("s"), in: .filer, under: "sort") == .command(.sortSize))
        #expect(result.keyMap.binding(for: try KeyChord.parse("t"), in: .filer, under: "sort") == .command(.sortTime))
    }

    @Test("既知の CommandID でなければマクロとして保持する")
    func unknownCommandBecomesMacro() throws {
        let result = KeymapParser.parse("""
            [filer]
            F9 = opendiff "$P/$F" "$O/$F"
            B  = &MENU $~/launcher.menu
            """)
        #expect(result.issues.isEmpty)
        #expect(result.keyMap.binding(for: try KeyChord.parse("F9"), in: .filer)
                == .macro("opendiff \"$P/$F\" \"$O/$F\""))
        #expect(result.keyMap.binding(for: try KeyChord.parse("b"), in: .filer)
                == .macro("&MENU $~/launcher.menu"))
    }

    @Test("行末コメントはマクロの # を壊さない")
    func trailingComment() throws {
        let result = KeymapParser.parse("""
            [filer]
            Up = cursor.up # ここはコメント
            F7 = echo '#tag'
            """)
        #expect(result.keyMap.binding(for: try KeyChord.parse("Up"), in: .filer) == .command(.cursorUp))
        #expect(result.keyMap.binding(for: try KeyChord.parse("F7"), in: .filer) == .macro("echo '#tag'"))
    }

    @Test("不正な行は issue として報告し、他の行は生かす")
    func reportsIssues() throws {
        let result = KeymapParser.parse("""
            [nosuchmode]
            [filer]
            これは壊れた行
            Nope = cursor.up
            Up   = cursor.up
            """)
        #expect(result.issues.count == 3)
        #expect(result.keyMap.binding(for: try KeyChord.parse("Up"), in: .filer) == .command(.cursorUp))
    }

    @Test("ユーザ設定は既定キーマップを上書きする")
    func userMapOverridesDefault() throws {
        var map = DefaultKeyMap.make()
        #expect(map.binding(for: try KeyChord.parse("q"), in: .filer) == .command(.appQuit))

        let user = KeymapParser.parse("""
            [filer]
            q = cursor.top
            """)
        map.merge(user.keyMap)
        #expect(map.binding(for: try KeyChord.parse("q"), in: .filer) == .command(.cursorTop))
        // 触っていない割り当ては残る
        #expect(map.binding(for: try KeyChord.parse("Up"), in: .filer) == .command(.cursorUp))
    }
}

@Suite("英数字キーのまとめ割り当て")
struct WildcardBindingParseTests {

    @Test("`^-[a-z0-9]` を設定ファイルで書ける")
    func parsesWildcardLine() throws {
        let result = KeymapParser.parse("""
            [filer]
            ^-[a-z0-9] = jump.firstChar
            """)
        #expect(result.issues.isEmpty)
        for token in ["^-a", "^-z", "^-0", "^-9"] {
            #expect(result.keyMap.binding(for: try KeyChord.parse(token), in: .filer)
                    == .command(.jumpFirstChar))
        }
        // 記号や特殊キーには当たらない
        #expect(result.keyMap.binding(for: try KeyChord.parse("^-;"), in: .filer) == nil)
    }

    @Test("修飾子を変えて移せる")
    func differentModifier() throws {
        let result = KeymapParser.parse("""
            [filer]
            a-[a-z0-9] = jump.firstChar
            """)
        #expect(result.issues.isEmpty)
        #expect(result.keyMap.binding(for: try KeyChord.parse("a-k"), in: .filer)
                == .command(.jumpFirstChar))
        #expect(result.keyMap.binding(for: try KeyChord.parse("^-k"), in: .filer) == nil)
    }

    @Test("ユーザ設定がまとめ割り当てを書いたら、既定のものは置き換わる")
    func userWildcardReplacesDefault() throws {
        var map = DefaultKeyMap.make()
        let user = KeymapParser.parse("""
            [filer]
            a-[a-z0-9] = jump.firstChar
            """)
        map.merge(user.keyMap)

        // 書き換えたのに古い割り当ても残る、という分かりにくさを避けている
        #expect(map.binding(for: try KeyChord.parse("a-k"), in: .filer) == .command(.jumpFirstChar))
        #expect(map.binding(for: try KeyChord.parse("^-k"), in: .filer) == nil)
    }

    @Test("修飾子の切り出しはキー本体の '-' を食わない")
    func splitModifiers() throws {
        #expect(try KeyChord.splitModifiers("c-s-x").body == "x")
        #expect(try KeyChord.splitModifiers("c--").body == "-")
        #expect(try KeyChord.splitModifiers("-").body == "-")
        #expect(try KeyChord.splitModifiers("^-[a-z0-9]").modifiers == [.control])
    }
}

@Suite("昔のコマンド名も読める")
struct CommandAliasTests {

    /// raw value は利用者の `keymap.conf` に書かれる名前。
    /// 変えたときに古い名前を受け続けないと、既にあるファイルが黙って壊れる。
    @Test("jump.bookmark は favorite.toggle として読める")
    func oldBookmarkName() {
        #expect(CommandID.named("jump.bookmark") == .favoriteToggle)
        #expect(CommandID.named("favorite.toggle") == .favoriteToggle)
    }

    @Test("設定ファイルに昔の名前が書いてあっても割り当たる")
    func parsesOldNameFromFile() {
        let result = KeymapParser.parse("[filer]\n; = jump.bookmark\n")
        #expect(result.issues.isEmpty)
        let chord = try! KeyChord.parse(";")
        #expect(result.keyMap.binding(for: chord, in: .filer) == .command(.favoriteToggle))
    }

    @Test("知らない名前は今までどおり読めない")
    func unknownNameStillFails() {
        #expect(CommandID.named("jump.nowhere") == nil)
    }

    @Test("別名が本物のコマンドを指している")
    func aliasesPointAtRealCommands() {
        for (old, id) in CommandID.aliases {
            #expect(CommandID(rawValue: old) == nil, "\(old) は現役の名前とぶつかっている")
            #expect(CommandID.allCases.contains(id))
        }
    }
}
