import CoreGraphics

/// 一覧 1 列分の、欄の x 座標。
///
/// **ラベル行と一覧本体がこれを共有する。** 別々に計算すると、
/// 片方だけ直したときにラベルと値がずれる。
public struct ColumnLayout: Sendable, Equatable {
    /// この列の左端
    public let originX: CGFloat
    public let width: CGFloat
    /// マーク（`*`）を描く位置
    public let markX: CGFloat
    /// 種別アイコンの左端。アイコンを出さない設定なら `iconWidth` が 0
    public let iconX: CGFloat
    public let iconWidth: CGFloat
    /// 名前の左端
    public let nameX: CGFloat
    /// 名前に使える幅
    public let nameWidth: CGFloat
    /// サイズ欄の左端（ラベルはここに左詰め）
    public let sizeLeft: CGFloat
    /// サイズ欄の右端（値はここに右詰め）
    public let sizeRight: CGFloat
    /// 日時の左端（ラベルも値もここに左詰め）
    public let dateX: CGFloat
    public let dateWidth: CGFloat
    /// 狭いときは日時 → サイズ の順に諦める
    public let showsSize: Bool
    public let showsDate: Bool

    /// 名前欄とサイズ欄の境目。ラベル行の縦罫線を引く位置
    public var nameSizeBoundary: CGFloat { sizeLeft - (sizeLeft - (nameX + nameWidth)) / 2 }
    /// サイズ欄と日時欄の境目
    public var sizeDateBoundary: CGFloat { dateX - (dateX - sizeRight) / 2 }
}

/// 一覧の桁割り。
///
/// **空白でパディングして揃えるのではなく、固定の x 座標を計算する。**
/// 等幅フォントでも日本語のグリフは ASCII のちょうど 2 倍幅ではないため
/// （フォントフォールバックで別のフォントが使われる）、
/// 文字数で詰めると日本語が混ざった行だけ右の欄がずれる。
public enum ListLayout {

    /// 名前に最低これだけは残す。狭いときに名前が 1 文字まで潰れるのを防ぐ。
    static let minimumNameCells: CGFloat = 8
    /// "yy/MM/dd HH:mm"
    static let dateCells: CGFloat = 14
    static let sizeCells: CGFloat = 9
    static let inset: CGFloat = 4

    /// アイコンと名前の間隔
    static let iconGap: CGFloat = 4

    /// - Parameters:
    ///   - count: 分割表示の列数（1〜3）
    ///   - totalWidth: 一覧全体の幅
    ///   - cell: 等幅フォントで 1 文字分の幅
    ///   - iconWidth: 種別アイコンの幅。0 ならアイコンを置かない
    public static func columns(
        count: Int, totalWidth: CGFloat, cell: CGFloat, iconWidth: CGFloat = 0
    ) -> [ColumnLayout] {
        let count = max(1, count)
        let columnWidth = totalWidth / CGFloat(count)
        let gap = cell

        // 入りきらないときは日時から諦め、それでも足りなければサイズも諦める
        var dateWidth = cell * dateCells
        var sizeWidth = cell * sizeCells
        // アイコンの分だけ名前に使える幅が減るので、欄を諦める判定にも見込む
        let reserved = cell * minimumNameCells + (iconWidth > 0 ? iconWidth + iconGap : 0)
        if columnWidth - dateWidth - sizeWidth - gap * 3 < reserved { dateWidth = 0 }
        if columnWidth - dateWidth - sizeWidth - gap * 3 < reserved { sizeWidth = 0 }
        let showsDate = dateWidth > 0
        let showsSize = sizeWidth > 0

        return (0..<count).map { index in
            let originX = CGFloat(index) * columnWidth
            let dateX = originX + columnWidth - inset - dateWidth
            let sizeRight = showsDate ? dateX - gap : originX + columnWidth - inset
            let markX = originX + inset
            let iconX = markX + cell
            let nameX = iconX + (iconWidth > 0 ? iconWidth + iconGap : 0)
            let nameRight = showsSize ? sizeRight - sizeWidth - gap : sizeRight
            return ColumnLayout(
                originX: originX,
                width: columnWidth,
                markX: markX,
                iconX: iconX,
                iconWidth: iconWidth,
                nameX: nameX,
                nameWidth: max(cell, nameRight - nameX),
                sizeLeft: sizeRight - sizeWidth,
                sizeRight: sizeRight,
                dateX: dateX,
                dateWidth: dateWidth,
                showsSize: showsSize,
                showsDate: showsDate)
        }
    }
}
