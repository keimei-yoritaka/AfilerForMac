/// カーソル位置の動かし方。
///
/// **一覧の窓もメニューの窓も同じ規則で動く**ようにするため、ここに一本化してある。
/// 剰余は負の数で落とし穴があり（`-1 % 5` は `-1`）、
/// 書くたびに間違えるのでテストで固定しておく。
public enum CursorMath {

    /// 端まで来たら反対側へ回り込む。`↑` `↓` の 1 行移動に使う。
    public static func wrapped(_ index: Int, by delta: Int, count: Int) -> Int {
        guard count > 0 else { return 0 }
        let moved = index + delta
        return ((moved % count) + count) % count
    }

    /// 端で止まる。ページ送りなど、行き過ぎても先頭・末尾で留めたいものに使う。
    public static func clamped(_ index: Int, by delta: Int, count: Int) -> Int {
        guard count > 0 else { return 0 }
        return min(max(0, index + delta), count - 1)
    }
}
