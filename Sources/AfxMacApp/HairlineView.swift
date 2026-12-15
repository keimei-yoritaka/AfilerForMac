import AppKit

/// 表示領域どうしを仕切る 1pt の線。
///
/// レイヤの背景色で塗らないこと。**レイヤの色は明るさを切り替えても付いてこない**ので、
/// ダークにしたときにライトの色が残る。`draw(_:)` で semantic color を使う。
@MainActor
final class HairlineView: NSView {

    static let thickness: CGFloat = 1

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        translatesAutoresizingMaskIntoConstraints = false
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var intrinsicContentSize: NSSize {
        NSSize(width: NSView.noIntrinsicMetric, height: Self.thickness)
    }

    override func draw(_ dirtyRect: NSRect) {
        Palette.color(.lineSeparator).setFill()
        bounds.intersection(dirtyRect).fill()
    }
}

/// シートやパネルの下地。
///
/// **塗らないビューを作らない。** 画面上は NSWindow が塗ってくれるので気づかないが、
/// ダークにすると下地が透けたまま残る（`PaneView` と設定シートで 2 度踏んだ）。
@MainActor
final class BackgroundView: NSView {
    override func draw(_ dirtyRect: NSRect) {
        NSColor.windowBackgroundColor.setFill()
        bounds.intersection(dirtyRect).fill()
    }
}
