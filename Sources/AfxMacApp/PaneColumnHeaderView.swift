import AppKit
import AfxCore

/// 一覧の最上段に出す欄のラベル（`Name` / `Size` / `Modified`）。
///
/// 桁は `ListLayout` を一覧本体と**共有する**。別々に計算すると、
/// 片方だけ直したときにラベルと値がずれる。
///
/// 縦の仕切りは**このラベル行の中だけ**に引く（一覧側までは伸ばさない）。
/// 行を目で追う邪魔になるため。Marta も同じ引き方をしている。
@MainActor
final class PaneColumnHeaderView: NSView {

    weak var model: PaneModel? { didSet { needsDisplay = true } }

    /// 一覧の右端に空いているスクロールバーの幅。
    /// **同じだけ空けないと、ラベルと値の桁がずれる。**
    var rightInset: CGFloat = 0 { didSet { if rightInset != oldValue { needsDisplay = true } } }

    static let preferredHeight: CGFloat = 18

    override var isFlipped: Bool { true }
    override var intrinsicContentSize: NSSize {
        NSSize(width: NSView.noIntrinsicMetric, height: Self.preferredHeight)
    }

    private var font: NSFont {
        .monospacedSystemFont(ofSize: max(9, (model?.fontSize ?? 12) - 1), weight: .medium)
    }

    private var charWidth: CGFloat {
        let cellFont = NSFont.monospacedSystemFont(ofSize: model?.fontSize ?? 12, weight: .regular)
        return ("0" as NSString).size(withAttributes: [.font: cellFont]).width
    }

    /// いま並べ替えに使っている欄。ここにだけ矢印を付ける。
    /// 拡張子順・属性順は対応する欄が無いので、どこにも付けない。
    private func arrow(for field: Field) -> String {
        guard let order = model?.sortOrder else { return "" }
        let matches: Bool
        switch field {
        case .name: matches = order.key == .name || order.key == .nameNumeric
        case .size: matches = order.key == .size
        case .modified: matches = order.key == .time
        }
        guard matches else { return "" }
        return order.ascending ? "▲" : "▼"
    }

    private enum Field { case name, size, modified }

    override func draw(_ dirtyRect: NSRect) {
        Palette.color(.bgColumnLabel).setFill()
        bounds.intersection(dirtyRect).fill()

        guard let model else { return }
        let attributes: [NSAttributedString.Key: Any] = [
            .font: font, .foregroundColor: Palette.color(.textColumnLabel),
        ]
        // 一覧と同じ桁割りを使う。アイコンの有無で名前欄の左端が動くので、
        // ここでも同じ条件で計算しないとラベルだけずれる
        let rowFont = NSFont.monospacedSystemFont(ofSize: model.fontSize, weight: .regular)
        let rowHeight = (rowFont.ascender - rowFont.descender + rowFont.leading).rounded(.up) + 2
        let iconSide = model.showIcons ? FileIconCache.side(forRowHeight: rowHeight) : 0
        let layouts = ListLayout.columns(
            count: model.columns, totalWidth: max(1, bounds.width - rightInset),
            cell: charWidth, iconWidth: iconSide)

        let textHeight = ("M" as NSString).size(withAttributes: attributes).height
        let baselineY = ((bounds.height - textHeight) / 2).rounded()

        /// ラベルは欄の左端、並べ替えの矢印は欄の**右端**（Marta と同じ置き方）。
        /// 名前にくっつけると、名前が長い欄で矢印だけ浮いて見える。
        func drawField(_ title: String, _ field: Field, left: CGFloat, right: CGFloat) {
            let label = title as NSString
            let labelWidth = label.size(withAttributes: attributes).width
            // ラベルすら入らない狭さなら、何も描かない方が散らからない
            guard right - left >= labelWidth else { return }
            label.draw(at: NSPoint(x: left, y: baselineY), withAttributes: attributes)

            let mark = arrow(for: field)
            guard !mark.isEmpty else { return }
            let markWidth = (mark as NSString).size(withAttributes: attributes).width
            let markX = right - markWidth
            guard markX >= left + labelWidth + 2 else { return }
            (mark as NSString).draw(at: NSPoint(x: markX, y: baselineY), withAttributes: attributes)
        }

        for (index, column) in layouts.enumerated() {
            drawField("Name", .name, left: column.nameX, right: column.nameX + column.nameWidth)
            if column.showsSize {
                drawField("Size", .size, left: column.sizeLeft, right: column.sizeRight)
            }
            if column.showsDate {
                drawField("Modified", .modified,
                          left: column.dateX, right: column.dateX + column.dateWidth)
            }

            // 縦の仕切り。ラベル行の高さいっぱいに、**この行の中だけ**引く
            // （一覧側まで伸ばすと、行を目で追う邪魔になる）
            Palette.color(.lineSeparator).setFill()
            // 分割表示の列の境目。ここは一覧側の区切り線と続きになる
            if index > 0 { fillDivider(at: column.originX) }
            if column.showsSize { fillDivider(at: column.nameSizeBoundary) }
            if column.showsSize && column.showsDate { fillDivider(at: column.sizeDateBoundary) }
        }
    }

    private func fillDivider(at x: CGFloat) {
        NSRect(x: x.rounded(), y: 0, width: HairlineView.thickness, height: bounds.height)
            .intersection(bounds)
            .fill()
    }
}
