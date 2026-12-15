import Testing
@testable import AfxCommand

/// docs/keymap.md §7 の状態機械を検証する。
@Suite("KeyDispatcher の状態機械")
struct KeyDispatcherTests {

    private func makeDispatcher() -> KeyDispatcher {
        KeyDispatcher(keyMap: DefaultKeyMap.make(), mode: .filer)
    }

    @Test("通常状態ではキーマップを引く")
    func normalDispatch() throws {
        let d = makeDispatcher()
        #expect(d.dispatch(try KeyChord.parse("Up")) == .command(.cursorUp))
        #expect(d.dispatch(try KeyChord.parse("q")) == .command(.appQuit))
        #expect(d.dispatch(try KeyChord.parse("c-Up")) == .command(.cursorTop))
    }

    @Test("割り当てが無いキーは unbound")
    func unbound() throws {
        let d = makeDispatcher()
        #expect(d.dispatch(try KeyChord.parse("^-Up")) == .unbound)
        #expect(d.dispatch(try KeyChord.parse("a-q")) == .unbound)
    }

    @Test("IME 変換中は一切横取りしない（優先度 1）")
    func imeComposingPassesThrough() throws {
        let d = makeDispatcher()
        d.isIMEComposing = true
        #expect(d.dispatch(try KeyChord.parse("Space")) == .passThrough)
        #expect(d.dispatch(try KeyChord.parse("q")) == .passThrough)
        #expect(d.dispatch(try KeyChord.parse("Esc")) == .passThrough)
    }

    @Test("入力中は数字がコマンドを起こさない（優先度 2）")
    func digitsDoNotFireWhileTyping() throws {
        let d = makeDispatcher()
        // 通常状態なら 2 は 2 分割表示
        #expect(d.dispatch(try KeyChord.parse("2")) == .command(.paneColumns2))

        // インクリメンタルサーチ中に "2024" と打っても分割表示は起きない
        d.isInputActive = true
        for key in ["2", "0", "2", "4"] {
            #expect(d.dispatch(try KeyChord.parse(key)) == .passThrough)
        }
    }

    @Test("入力中でも Esc は中断として横取りする")
    func escapeInterruptsInput() throws {
        let d = makeDispatcher()
        d.isInputActive = true
        #expect(d.dispatch(try KeyChord.parse("Esc")) == .command(.modeCancel))
    }

    @Test("S の 2 ストロークでソート属性が決まる（優先度 3）")
    func twoStrokeSort() throws {
        let d = makeDispatcher()
        #expect(d.dispatch(try KeyChord.parse("s")) == .prefixPending("sort"))
        #expect(d.state == .prefix("sort"))
        #expect(d.dispatch(try KeyChord.parse("e")) == .command(.sortExt))
        #expect(d.state == .normal)
    }

    @Test("前置キー待ちは Esc で解除される")
    func prefixCancelledByEscape() throws {
        let d = makeDispatcher()
        _ = d.dispatch(try KeyChord.parse("s"))
        #expect(d.dispatch(try KeyChord.parse("Esc")) == .prefixCancelled)
        #expect(d.state == .normal)
    }

    @Test("前置キー待ち中の未定義キーは何も起こさず待ちだけ解除する")
    func prefixCancelledByUnknownKey() throws {
        let d = makeDispatcher()
        _ = d.dispatch(try KeyChord.parse("s"))
        // 'z' は sort 配下に無い。通常状態の割り当てにフォールバックもしない。
        #expect(d.dispatch(try KeyChord.parse("z")) == .prefixCancelled)
        #expect(d.state == .normal)
    }

    @Test("前置キー待ちより IME と入力状態が優先される")
    func priorityOrder() throws {
        let d = makeDispatcher()
        _ = d.dispatch(try KeyChord.parse("s"))
        #expect(d.state == .prefix("sort"))
        d.isInputActive = true
        #expect(d.dispatch(try KeyChord.parse("e")) == .passThrough)
        // 入力状態を抜ければ待ちは残っている
        d.isInputActive = false
        #expect(d.dispatch(try KeyChord.parse("e")) == .command(.sortExt))
    }
}
