import AppKit
import AfxCommand

/// NSEvent → KeyChord。
///
/// **US 配列を正準とする**（docs/keymap.md §1）ため、`charactersIgnoringModifiers` ではなく
/// 仮想キーコードから US 刻印を引く。理由:
///   - `charactersIgnoringModifiers` は Shift を反映するので `s-8` が `*` として届き、
///     刻印ベースの表と一致しない
///   - Option 併用時は文字が化ける
///   - キーコード表なら現在の入力ソースに左右されず、常に同じ物理位置に同じ意味が乗る
enum KeyEventTranslator {
    /// 仮想キーコード → US 配列の刻印（修飾なし）
    private static let characterByKeyCode: [UInt16: Character] = [
        0: "a", 1: "s", 2: "d", 3: "f", 4: "h", 5: "g", 6: "z", 7: "x", 8: "c", 9: "v",
        11: "b", 12: "q", 13: "w", 14: "e", 15: "r", 16: "y", 17: "t",
        18: "1", 19: "2", 20: "3", 21: "4", 22: "6", 23: "5", 24: "=", 25: "9", 26: "7",
        27: "-", 28: "8", 29: "0", 30: "]", 31: "o", 32: "u", 33: "[", 34: "i", 35: "p",
        37: "l", 38: "j", 39: "'", 40: "k", 41: ";", 42: "\\", 43: ",", 44: "/",
        45: "n", 46: "m", 47: ".", 50: "`",
    ]

    private static let namedByKeyCode: [UInt16: NamedKey] = [
        36: .enter, 76: .enter,          // Return / テンキー Enter
        48: .tab, 49: .space, 51: .backspace, 53: .escape, 117: .forwardDelete,
        115: .home, 116: .pageUp, 119: .end, 121: .pageDown,
        123: .left, 124: .right, 125: .down, 126: .up,
        122: .f1, 120: .f2, 99: .f3, 118: .f4, 96: .f5, 97: .f6,
        98: .f7, 100: .f8, 101: .f9, 109: .f10, 103: .f11, 111: .f12,
    ]

    static func chord(from event: NSEvent) -> KeyChord? {
        var modifiers: KeyChord.Modifiers = []
        let flags = event.modifierFlags
        if flags.contains(.command) { modifiers.insert(.command) }
        if flags.contains(.shift) { modifiers.insert(.shift) }
        if flags.contains(.option) { modifiers.insert(.option) }
        if flags.contains(.control) { modifiers.insert(.control) }

        if let named = namedByKeyCode[event.keyCode] {
            return KeyChord(.named(named), modifiers)
        }
        if let character = characterByKeyCode[event.keyCode] {
            return KeyChord(.character(character), modifiers)
        }
        return nil
    }
}
