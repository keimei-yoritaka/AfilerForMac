import AppKit
import AfxCore

@MainActor
protocol PaneHeaderViewDelegate: AnyObject {
    /// パンくずの区切りが押された。飛べたら true
    func paneHeader(_ view: PaneHeaderView, didChoose path: String)
    func paneHeaderDidRequestFocus(_ view: PaneHeaderView)
}

/// 窓の上端に出すカレントディレクトリ。
///
/// `/ › Users › you › Downloads` のパンくずで出す（Marta に合わせた）。
/// **押せば、その階層へ飛ぶ。**
///
/// NSTextField ではなく自前描画にしたのは、フレームもテキストも正しいのに
/// 表示されない事象があったため。一覧と同じ描き方に揃えて確実に出す。
@MainActor
final class PaneHeaderView: NSView {

    weak var delegate: PaneHeaderViewDelegate?

    var path: String = "" { didSet { if path != oldValue { rebuild() } } }
    var isActivePane: Bool = false { didSet { needsDisplay = true } }
    /// 書庫の中を見ている間は押しても飛べない（実在しないパスなので）
    var isClickable: Bool = true { didSet { needsDisplay = true } }

    static let preferredHeight: CGFloat = 20

    private var segments: [BreadcrumbSegment] = []
    /// 描いた結果の当たり判定。押されたときに引く
    private var hitBoxes: [(rect: NSRect, path: String)] = []
    private var hoveredPath: String?
    private var trackingArea: NSTrackingArea?

    override var isFlipped: Bool { true }
    override var intrinsicContentSize: NSSize {
        NSSize(width: NSView.noIntrinsicMetric, height: Self.preferredHeight)
    }

    private var font: NSFont {
        .monospacedSystemFont(ofSize: 11, weight: isActivePane ? .bold : .regular)
    }

    private func rebuild() {
        segments = Breadcrumb.segments(for: path)
        needsDisplay = true
    }

    // MARK: - 描画

    private static let inset: CGFloat = 6
    private static let gap: CGFloat = 5

    override func draw(_ dirtyRect: NSRect) {
        // アクティブ側はアクセント色で塗って、どちらの窓を操作しているか一目で分かるようにする
        Palette.color(isActivePane ? .bgPathActive : .bgPathInactive).setFill()
        bounds.intersection(dirtyRect).fill()

        Palette.color(.lineSeparator).setFill()
        NSRect(x: 0, y: bounds.maxY - 1, width: bounds.width, height: 1)
            .intersection(bounds).fill()

        hitBoxes.removeAll(keepingCapacity: true)

        let font = self.font
        let available = bounds.width - Self.inset * 2
        guard available > 0, !segments.isEmpty else { return }

        // アクセント色にしない。ダークだと青系は地に沈んで読みにくい。
        // どちらの窓がアクティブかは、この帯の**下地の色**で分かる
        let labelColor = Palette.color(.textPath)
        let base: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: labelColor]
        let dim: [NSAttributedString.Key: Any] = [
            .font: font, .foregroundColor: Palette.color(.textDimmed),
        ]

        func measure(_ text: String) -> CGFloat {
            (text as NSString).size(withAttributes: base).width
        }
        let fitted = Breadcrumb.fit(segments, width: available, measure: measure)

        let textHeight = ("M" as NSString).size(withAttributes: base).height
        let y = ((bounds.height - 1 - textHeight) / 2).rounded()
        var x = Self.inset

        for (index, segment) in fitted.enumerated() {
            if index > 0 {
                let separator = Breadcrumb.separator as NSString
                separator.draw(at: NSPoint(x: x, y: y), withAttributes: dim)
                x += separator.size(withAttributes: dim).width + Self.gap
            }

            let label = segment.label as NSString
            let width = label.size(withAttributes: base).width
            let isHovered = isClickable && !segment.isEllipsis && hoveredPath == segment.path

            if isHovered {
                // いま押せる区切りを控えめに示す
                Palette.color(.accent).withAlphaComponent(0.22).setFill()
                NSBezierPath(
                    roundedRect: NSRect(x: x - 3, y: 1, width: width + 6, height: bounds.height - 3),
                    xRadius: 3, yRadius: 3).fill()
            }
            label.draw(at: NSPoint(x: x, y: y), withAttributes: segment.isEllipsis ? dim : base)

            if !segment.isEllipsis {
                hitBoxes.append((NSRect(x: x - 3, y: 0, width: width + 6, height: bounds.height),
                                 segment.path))
            }
            x += width + Self.gap
        }
    }

    // MARK: - マウス

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea { removeTrackingArea(trackingArea) }
        let area = NSTrackingArea(
            rect: bounds, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow],
            owner: self, userInfo: nil)
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseMoved(with event: NSEvent) {
        guard isClickable else { return }
        let point = convert(event.locationInWindow, from: nil)
        let hit = hitBoxes.first { $0.rect.contains(point) }?.path
        if hit != hoveredPath {
            hoveredPath = hit
            needsDisplay = true
        }
    }

    override func mouseExited(with event: NSEvent) {
        guard hoveredPath != nil else { return }
        hoveredPath = nil
        needsDisplay = true
    }

    override func mouseDown(with event: NSEvent) {
        delegate?.paneHeaderDidRequestFocus(self)
        guard isClickable else { return }
        let point = convert(event.locationInWindow, from: nil)
        guard let hit = hitBoxes.first(where: { $0.rect.contains(point) }) else { return }
        delegate?.paneHeader(self, didChoose: hit.path)
    }

    override func resetCursorRects() {
        super.resetCursorRects()
        guard isClickable else { return }
        for box in hitBoxes { addCursorRect(box.rect, cursor: .pointingHand) }
    }
}
