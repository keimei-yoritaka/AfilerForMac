import Testing
@testable import AfxCommand

@Suite("KeyChord のパースと表記")
struct KeyChordTests {

    @Test("修飾子の順序に依存しない")
    func modifierOrderIsIrrelevant() throws {
        let a = try KeyChord.parse("c-s-a-x")
        let b = try KeyChord.parse("a-s-c-x")
        #expect(a == b)
        #expect(a.modifiers == [.command, .shift, .option])
    }

    @Test("Control は ^- で表す")
    func controlModifier() throws {
        let chord = try KeyChord.parse("^-a")
        #expect(chord.modifiers == [.control])
        #expect(chord.key == .character("a"))
    }

    @Test("英字は小文字に正規化される")
    func lettersAreLowercased() throws {
        #expect(try KeyChord.parse("C") == KeyChord("c"))
        #expect(try KeyChord.parse("s-C") == KeyChord("c", [.shift]))
    }

    @Test("US 刻印の記号キー")
    func symbolKeys() throws {
        // '*' は s-8、':' は s-; として表現される（docs/keymap.md §1）
        #expect(try KeyChord.parse("s-8") == KeyChord("8", [.shift]))
        #expect(try KeyChord.parse("s-;") == KeyChord(";", [.shift]))
        #expect(try KeyChord.parse("s-'") == KeyChord("'", [.shift]))
        #expect(try KeyChord.parse("[") == KeyChord("["))
    }

    @Test("キー本体が '-' でも修飾子と混同しない")
    func hyphenAsKeyBody() throws {
        #expect(try KeyChord.parse("-") == KeyChord("-"))
        #expect(try KeyChord.parse("c--") == KeyChord("-", [.command]))
        #expect(try KeyChord.parse("s--") == KeyChord("-", [.shift]))
        #expect(try KeyChord.parse("a--") == KeyChord("-", [.option]))
    }

    @Test("特殊キーの名前")
    func namedKeys() throws {
        #expect(try KeyChord.parse("Enter") == KeyChord(.enter))
        #expect(try KeyChord.parse("BS") == KeyChord(.backspace))
        #expect(try KeyChord.parse("a-Up") == KeyChord(.up, [.option]))
        #expect(try KeyChord.parse("F12") == KeyChord(.f12))
        #expect(try KeyChord.parse("PgDn") == KeyChord(.pageDown))
    }

    @Test("token は正準順で往復する")
    func tokenRoundTrip() throws {
        for text in ["c-s-a-^-x", "a-Up", "s-8", "c--", "F5", "Esc"] {
            let chord = try KeyChord.parse(text)
            #expect(try KeyChord.parse(chord.token) == chord)
        }
    }

    @Test("不正な入力はエラーになる")
    func invalidInput() {
        #expect(throws: KeyChord.ParseError.self) { try KeyChord.parse("") }
        #expect(throws: KeyChord.ParseError.self) { try KeyChord.parse("Nope") }
    }
}
