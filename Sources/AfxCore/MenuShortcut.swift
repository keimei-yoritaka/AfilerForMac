import Foundation

/// メニューの行に上から順で振るショートカット。
///
/// **`0`〜`9` の 10 個だけ**。11 行目からは振らない（カーソル移動と `Enter` で選ぶ）。
///
/// 数字キーは左から `1` だが、**0 から始める**。
/// 一覧の先頭は 0 番目という数え方に揃えた方が、
/// 「何番目か」を目で数えたときにそのまま押せる。
///
/// アルファベットまで伸ばすことも考えたが、やめた。
/// `a` `b` `c` … は「何番目か」と結び付かず、結局は目で探すことになるので、
/// それならカーソルを動かした方が早い。
public enum MenuShortcut {

    public static let characters = Array("0123456789")

    /// 上から `index` 番目（0 始まり）の行に振る文字。11 行目以降は nil。
    public static func character(at index: Int) -> Character? {
        characters.indices.contains(index) ? characters[index] : nil
    }

    /// 押された文字が何行目を指すか。振っていない文字なら nil。
    public static func index(of character: Character) -> Int? {
        characters.firstIndex(of: character)
    }
}
