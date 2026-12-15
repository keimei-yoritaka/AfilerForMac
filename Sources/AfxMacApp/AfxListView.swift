import AppKit
import AfxCore
import AfxFileOps

@MainActor
protocol AfxListViewDelegate: AnyObject {
    /// true を返したらイベントを消費した扱いにする
    func listView(_ view: AfxListView, handle event: NSEvent) -> Bool
    func listViewDidRequestFocus(_ view: AfxListView)

    /// `index` の行を掴んでドラッグを始めるときに運ぶもの。空を返せばドラッグしない
    func listView(_ view: AfxListView, dragSourcesAt index: Int) -> [URL]
    /// 落とし先のディレクトリ。`index` はカーソル下のディレクトリ行（無ければ nil）。
    /// nil を返すと受け付けない（書庫の中など）
    func listView(_ view: AfxListView, dropDestinationAt index: Int?) -> URL?
    func listView(_ view: AfxListView, didDrop urls: [URL], as kind: FileOpKind, into directory: URL)

    /// ダブルクリックされた。Finder と同じく「開く」
    func listViewDidDoubleClick(_ view: AfxListView)
    /// 右クリック（または ⌃クリック）されたときに出すメニュー
    func listViewContextMenu(_ view: AfxListView) -> NSMenu?
    /// 右クリックの前に、その行を選び直す
    func listView(_ view: AfxListView, prepareContextMenuAt index: Int?)
}

/// ファイル一覧の描画。
///
/// NSTableView ではなく自前描画にした理由:
///   - あふw の 1〜3 列分割表示は NSTableView では素直に書けない
///   - 全体が等幅テキストのグリッドなので、行を直接描いた方が単純かつ速い
///   - スクロールではなくページ送りで動くので NSScrollView が要らない
@MainActor
final class AfxListView: NSView {
    weak var delegate: AfxListViewDelegate?

    var model: PaneModel? {
        didSet {
            topIndex = 0
            isFreeScrolled = false
            lastKnownCursor = -1
            scroll.reset()
            needsDisplay = true
        }
    }
    var isActivePane: Bool = false { didSet { needsDisplay = true } }

    private var topIndex: Int = 0

    /// ホイール／トラックパッドの送り量を行数に直す
    private var scroll = ScrollAccumulator()
    /// ホイールで自由に送った状態。**カーソルが動くまではこの位置を保つ**
    private var isFreeScrolled = false
    /// 前回 `scrollCursorIntoView()` を通ったときのカーソル位置
    private var lastKnownCursor = -1

    /// 縦のスクロールバー。**一覧が画面に収まらないときだけ出す。**
    ///
    /// `NSScroller` を置く案は取りやめた。オーバーレイ系のスクローラは
    /// `cacheDisplay` に写らず、**このリポジトリでは目で確かめられない**。
    /// 見えない部品は持たない方針にして、一覧と同じく自前で描く
    /// （配色にも追従できる）。
    static let scrollBarWidth: CGFloat = 12
    /// つまみの太さ
    private static let knobThickness: CGFloat = 6
    /// いま空けている幅（出ていなければ 0）
    private(set) var scrollerGutter: CGFloat = 0
    /// 空ける幅が変わったことをラベル行にも伝える（桁がずれないように）
    var onGutterChange: ((CGFloat) -> Void)?
    /// つまみを掴んでいる間の、つまみ上端とポインタの差
    private var knobGrabOffset: CGFloat?

    /// 桁の計算に使える幅。スクロールバーの分を除く
    private var contentWidth: CGFloat { max(1, bounds.width - scrollerGutter) }

    /// mouseDown の位置と行。ここから少し動いたらドラッグの開始とみなす
    private var mouseDownPoint: CGPoint?
    private var mouseDownIndex: Int?

    /// ドロップを受けられる状態か。受けられるなら枠を光らせる
    private var isDropTarget = false
    /// 落とし先がディレクトリ行のときその index。nil ならこの窓のカレントディレクトリ
    private var dropRow: Int?
    /// いま上を通っているものの URL。`draggingUpdated` はマウスが動くたびに来るので、
    /// そのたびにペーストボードを読み直さない
    private var incomingURLs: [URL] = []
    /// 同じものを比べるための正規化済みパス。一緒に作っておく
    private var incomingPaths: Set<String> = []

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        // Finder からも他方の窓からもファイル URL で受け取る
        registerForDraggedTypes([.fileURL])

    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    private var font: NSFont {
        NSFont.monospacedSystemFont(ofSize: model?.fontSize ?? 12, weight: .regular)
    }
    private var rowHeight: CGFloat { (font.ascender - font.descender + font.leading).rounded(.up) + 2 }
    private var charWidth: CGFloat { ("0" as NSString).size(withAttributes: [.font: font]).width }

    /// 1 列あたりの行数
    var rowsPerColumn: Int { max(1, Int(bounds.height / rowHeight)) }
    /// 1 画面に収まる件数
    var pageCapacity: Int { rowsPerColumn * max(1, model?.columns ?? 1) }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func becomeFirstResponder() -> Bool { needsDisplay = true; return true }
    override func resignFirstResponder() -> Bool { needsDisplay = true; return true }

    // MARK: - キー入力

    /// 修飾なし・Option・Control のキーはここに来る
    override func keyDown(with event: NSEvent) {
        if delegate?.listView(self, handle: event) == true { return }
        // 割り当てが無いキーは NSBeep せず黙って捨てる（ファイラでは打鍵が多いため）
    }

    /// ⌘ を含むキーはメニュー経由で performKeyEquivalent に来る。
    /// メインメニューからキーエクイバレントを全部外してあるので、ここで確実に受け取れる。
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard window?.firstResponder === self else { return false }
        return delegate?.listView(self, handle: event) == true
    }

    override func mouseDown(with event: NSEvent) {
        delegate?.listViewDidRequestFocus(self)
        mouseDownPoint = nil
        mouseDownIndex = nil
        guard let model else { return }
        let point = convert(event.locationInWindow, from: nil)

        // スクロールバーの上なら、行ではなくそちらを操作する
        if handleScrollBarMouseDown(at: point) { return }

        // ダブルクリックは Finder と同じ「開く」。
        // 1 打目でカーソルが移っているので、そのまま実行してよい
        if event.clickCount == 2 {
            if let index = entryIndex(at: point), model.entries.indices.contains(index) {
                model.setCursor(index)
                needsDisplay = true
                delegate?.listViewDidDoubleClick(self)
            }
            return
        }
        // ここではまだドラッグを始めない。押しただけなのか運ぶつもりなのかは
        // mouseDragged で距離を見てから決める
        mouseDownPoint = point
        if let index = entryIndex(at: point), model.entries.indices.contains(index) {
            mouseDownIndex = index
            model.setCursor(index)
            needsDisplay = true
        }
    }

    override func mouseDragged(with event: NSEvent) {
        let dragPoint = convert(event.locationInWindow, from: nil)
        if knobGrabOffset != nil {
            dragScrollBar(to: dragPoint)
            return
        }
        guard let start = mouseDownPoint, let index = mouseDownIndex else { return }
        let point = dragPoint
        // 数ピクセルの震えでドラッグが始まると、ただクリックしたつもりのときに驚く
        guard hypot(point.x - start.x, point.y - start.y) >= 4 else { return }
        mouseDownPoint = nil
        mouseDownIndex = nil
        beginDrag(from: index, with: event)
    }

    override func mouseUp(with event: NSEvent) {
        mouseDownPoint = nil
        mouseDownIndex = nil
        knobGrabOffset = nil
    }

    private func entryIndex(at point: CGPoint) -> Int? {
        guard let model, !model.entries.isEmpty else { return nil }
        let columns = max(1, model.columns)
        let columnWidth = contentWidth / CGFloat(columns)
        let column = min(columns - 1, max(0, Int(point.x / columnWidth)))
        let row = Int(point.y / rowHeight)
        guard row >= 0, row < rowsPerColumn else { return nil }
        return topIndex + column * rowsPerColumn + row
    }

    /// 右クリック（と ⌃クリック）。AppKit がこの経路でメニューを尋ねてくる。
    override func menu(for event: NSEvent) -> NSMenu? {
        delegate?.listViewDidRequestFocus(self)
        let point = convert(event.locationInWindow, from: nil)
        let index = entryIndex(at: point).flatMap {
            model?.entries.indices.contains($0) == true ? $0 : nil
        }
        // 押した行を選び直してからメニューを組む（Finder と同じ）
        delegate?.listView(self, prepareContextMenuAt: index)
        needsDisplay = true
        return delegate?.listViewContextMenu(self)
    }

    /// `entryIndex(at:)` の逆。画面に出ていない行は nil。
    private func rect(forIndex index: Int) -> NSRect? {
        guard let model else { return nil }
        let columns = max(1, model.columns)
        let rows = rowsPerColumn
        let offset = index - topIndex
        guard offset >= 0, offset < rows * columns else { return nil }
        let columnWidth = contentWidth / CGFloat(columns)
        return NSRect(
            x: CGFloat(offset / rows) * columnWidth,
            y: CGFloat(offset % rows) * rowHeight,
            width: columnWidth, height: rowHeight)
    }

    // MARK: - スクロール位置

    func scrollCursorIntoView() {
        guard let model, !model.entries.isEmpty else {
            topIndex = 0
            isFreeScrolled = false
            lastKnownCursor = -1
            return
        }
        // **カーソルが動いたらそちらを優先する。** ホイールで送った位置は捨てる。
        // こうしないと、キーで動かしたカーソルが画面の外に居座る。
        if model.cursor != lastKnownCursor { isFreeScrolled = false }
        lastKnownCursor = model.cursor

        if !isFreeScrolled {
            let capacity = pageCapacity
            if model.cursor < topIndex {
                topIndex = model.cursor
            } else if model.cursor >= topIndex + capacity {
                topIndex = model.cursor - capacity + 1
            }
        }
        topIndex = clampedTopIndex(topIndex)
        updateScroller()
        needsDisplay = true
    }

    /// 必要以上に送らない。
    ///
    /// 初期レイアウトで高さが 0 のときに `topIndex` が進んでしまい、
    /// その後ウィンドウが広がっても戻らず、先頭の `..` が隠れたままになっていた。
    private func clampedTopIndex(_ value: Int) -> Int {
        guard let model else { return 0 }
        return min(max(0, value), max(0, model.entries.count - pageCapacity))
    }

    // MARK: - スクロールバー

    /// 一覧が画面に収まっているか
    private var fitsOnScreen: Bool {
        guard let model else { return true }
        return model.entries.count <= pageCapacity
    }

    /// いまのつまみの位置と長さ。出す必要が無ければ nil
    private var scrollBarMetrics: ScrollBarMetrics? {
        guard let model else { return nil }
        return ScrollBar.metrics(
            topIndex: topIndex, visibleCount: pageCapacity,
            totalCount: model.entries.count, trackLength: bounds.height)
    }

    /// 出す / 引っ込めるを決める。`topIndex` や件数が変わったあとは必ず通すこと。
    private func updateScroller() {
        let needed = !fitsOnScreen
        let gutter = needed ? Self.scrollBarWidth : 0
        guard gutter != scrollerGutter else { return }
        scrollerGutter = gutter
        // 桁割りが変わるので、ラベル行にも同じ幅を空けてもらう
        onGutterChange?(gutter)
        needsDisplay = true
    }

    /// スクロールバーの帯（つまみが無くてもこの幅は当たり判定に使う）
    private var scrollBarRect: NSRect {
        NSRect(x: bounds.maxX - Self.scrollBarWidth, y: 0,
               width: Self.scrollBarWidth, height: bounds.height)
    }

    private func knobRect(_ metrics: ScrollBarMetrics) -> NSRect {
        let inset = (Self.scrollBarWidth - Self.knobThickness) / 2
        return NSRect(
            x: bounds.maxX - Self.scrollBarWidth + inset,
            y: metrics.knobOffset,
            width: Self.knobThickness,
            height: metrics.knobLength)
    }

    fileprivate func drawScrollBar() {
        guard let metrics = scrollBarMetrics else { return }
        // 軌道は描かない（Marta と同じく、つまみだけを浮かせる）
        Palette.color(.textDimmed).withAlphaComponent(0.55).setFill()
        NSBezierPath(
            roundedRect: knobRect(metrics),
            xRadius: Self.knobThickness / 2, yRadius: Self.knobThickness / 2).fill()
    }

    /// スクロールバーの上で押された。true を返したら行の処理はしない。
    private func handleScrollBarMouseDown(at point: NSPoint) -> Bool {
        guard let metrics = scrollBarMetrics, scrollBarRect.contains(point) else { return false }

        let knob = knobRect(metrics)
        if knob.contains(point) {
            // 掴んだ位置を覚えておく。覚えないとつまみが指の先に飛ぶ
            knobGrabOffset = point.y - knob.minY
        } else {
            // 軌道を押したらページ送り
            let capacity = pageCapacity
            topIndex = clampedTopIndex(point.y < knob.minY ? topIndex - capacity : topIndex + capacity)
            isFreeScrolled = true
            needsDisplay = true
        }
        return true
    }

    private func dragScrollBar(to point: NSPoint) {
        guard let grab = knobGrabOffset, let model else { return }
        let next = ScrollBar.topIndex(
            forKnobOffset: point.y - grab,
            visibleCount: pageCapacity,
            totalCount: model.entries.count,
            trackLength: bounds.height)
        guard next != topIndex else { return }
        topIndex = clampedTopIndex(next)
        isFreeScrolled = true
        needsDisplay = true
    }

    // MARK: - ホイール

    /// マウスのホイールとトラックパッドで一覧を送る。
    ///
    /// **カーソルは動かさない**（Finder と同じ「眺めるための送り」）。
    /// 送った位置はカーソルが動くまで保たれ、キーを押すとカーソルの側へ戻る。
    ///
    /// フォーカスは奪わない。ポインタの下にある窓が送られるだけで、
    /// どちらの窓を操作しているかは変わらない。
    override func scrollWheel(with event: NSEvent) {
        guard let model, !model.entries.isEmpty else { return }
        // 全部見えているなら送る先が無い
        guard model.entries.count > pageCapacity else { return }

        let lines = scroll.lines(
            for: event.scrollingDeltaY,
            rowHeight: rowHeight,
            isPrecise: event.hasPreciseScrollingDeltas)
        guard lines != 0 else { return }

        // 正なら「先頭側を見る」向きなので、topIndex は減る
        let next = clampedTopIndex(topIndex - lines)
        guard next != topIndex else { return }
        topIndex = next
        isFreeScrolled = true
        updateScroller()
        needsDisplay = true
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        scrollCursorIntoView()
    }

    // MARK: - 描画

    /// 名前を欄に収めた結果のキャッシュ。二分探索で毎行measureすると重いので、
    /// フォントと欄幅が変わらない間は使い回す。
    private var fitCache: [String: String] = [:]
    private var fitCacheKey: String = ""

    private func measure(_ text: String, font: NSFont) -> CGFloat {
        (text as NSString).size(withAttributes: [.font: font]).width
    }

    /// 名前欄に収まる形に整える。
    ///
    /// **空白で桁を揃えるのはやめた。** 等幅フォントでも日本語のグリフは
    /// ASCII のちょうど 2 倍幅ではないため（フォントフォールバック）、
    /// 文字数でパディングすると CJK が混ざった行だけ右の列がずれる。
    /// 名前は実測して切り詰め、サイズ・日時は固定の x 座標に描く。
    private func fittedName(_ text: String, width: CGFloat, font: NSFont) -> String {
        if let cached = fitCache[text] { return cached }
        let fitted = TextFit.truncateMiddle(text, fitting: width) { self.measure($0, font: font) }
        fitCache[text] = fitted
        return fitted
    }

    override func draw(_ dirtyRect: NSRect) {
        // dirtyRect で塗ってはいけない。自分の bounds より大きい矩形が渡されることがあり、
        // そのまま塗ると兄弟ビュー（上のパス帯）まで白く潰してしまう。
        Palette.color(.bgList).setFill()
        bounds.intersection(dirtyRect).fill()

        guard let model else { return }
        let columns = max(1, model.columns)
        let columnWidth = contentWidth / CGFloat(columns)
        let rows = rowsPerColumn

        // 縞はスクロールバーの下まで通す。途中で切れると帯が中途半端に見える
        drawStripes(rows: rows, style: model.rowStyle, clip: dirtyRect)
        let font = self.font
        let cell = charWidth

        // 桁割りはラベル行と共有する。別々に計算するとラベルと値がずれる
        let iconSide = model.showIcons ? FileIconCache.side(forRowHeight: rowHeight) : 0
        let layouts = ListLayout.columns(
            count: columns, totalWidth: contentWidth, cell: cell, iconWidth: iconSide)

        let cacheKey = "\(font.pointSize)/\(columnWidth)"
        if cacheKey != fitCacheKey {
            fitCacheKey = cacheKey
            fitCache.removeAll(keepingCapacity: true)
        }

        for (column, layout) in layouts.enumerated() {
            let originX = layout.originX
            let markX = layout.markX
            let nameX = layout.nameX
            let nameWidth = layout.nameWidth
            let sizeRight = layout.sizeRight
            let dateX = layout.dateX
            let showsSize = layout.showsSize
            let showsDate = layout.showsDate

            for row in 0..<rows {
                let index = topIndex + column * rows + row
                guard model.entries.indices.contains(index) else { continue }
                let entry = model.entries[index]

                let rect = NSRect(
                    x: originX, y: CGFloat(row) * rowHeight,
                    width: columnWidth, height: rowHeight)

                let isCursor = index == model.cursor
                let isMarked = model.isMarked(entry)

                if isCursor {
                    Palette.color(isActivePane ? .bgCursorActive : .bgCursorInactive).setFill()
                    rect.fill()
                } else if isMarked {
                    Palette.color(.bgMarked).setFill()
                    rect.fill()
                }

                // **フォルダを青くしない。** ダークだと青系は地に沈んで読みにくい。
                // 種別はアイコンと末尾の `/` で分かるので、色はファイルと揃える
                // （Marta も同じ）。隠しファイルはフォルダでも淡くする。
                let color: NSColor
                if isCursor && isActivePane {
                    color = Palette.color(.textCursor)
                } else if entry.isParent || entry.isHidden {
                    color = Palette.color(.textDimmed)
                } else if entry.behavesAsDirectory {
                    color = Palette.color(.textDirectory)
                } else {
                    color = Palette.color(.textFile)
                }
                let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
                let baselineY = rect.minY + 1

                if isMarked {
                    ("*" as NSString).draw(at: NSPoint(x: markX, y: baselineY), withAttributes: attributes)
                }

                if iconSide > 0 {
                    let icon = FileIconCache.shared.icon(for: entry, side: iconSide)
                    let iconRect = NSRect(
                        x: layout.iconX,
                        y: rect.minY + ((rowHeight - iconSide) / 2).rounded(),
                        width: iconSide, height: iconSide)
                    // アイコンは淡くしない。隠しファイルは名前だけ淡くして、絵は色のまま
                    // （Marta もそうしている。種別が読み取れることの方が大事）。
                    //
                    // **`respectFlipped: true` を忘れないこと。** この view は isFlipped なので、
                    // 付けないとアイコンが上下逆さまに描かれる（フォルダのタブが下に来る）。
                    icon.draw(in: iconRect, from: .zero, operation: .sourceOver,
                              fraction: 1.0, respectFlipped: true, hints: nil)
                }

                let isDirectory = entry.behavesAsDirectory && !entry.isParent
                var name = entry.name
                if isDirectory { name += "/" }
                let fitted = fittedName(name, width: nameWidth, font: font)
                (fitted as NSString).draw(at: NSPoint(x: nameX, y: baselineY), withAttributes: attributes)

                if showsSize {
                    // フォルダは `--`（Marta に合わせた）。`..` は何も出さない —
                    // 「一つ上」に大きさという概念が無いので、書くと嘘になる
                    let size: String
                    if entry.isParent {
                        size = ""
                    } else if isDirectory {
                        size = "--"
                    } else {
                        size = ByteFormat.format(entry.size, style: model.sizeStyle)
                    }
                    (size as NSString).draw(
                        at: NSPoint(x: sizeRight - measure(size, font: font), y: baselineY),
                        withAttributes: attributes)
                }

                if showsDate, !entry.isParent {
                    let date = Self.dateFormatter.string(from: entry.modificationDate)
                    (date as NSString).draw(
                        at: NSPoint(x: dateX, y: baselineY), withAttributes: attributes)
                }
            }
        }

        drawScrollBar()
        drawDropHighlight()

        // 列の区切り線
        if columns > 1 {
            Palette.color(.lineSeparator).setStroke()
            for column in 1..<columns {
                let path = NSBezierPath()
                path.move(to: NSPoint(x: CGFloat(column) * columnWidth, y: 0))
                path.line(to: NSPoint(x: CGFloat(column) * columnWidth, y: bounds.height))
                path.lineWidth = 1
                path.stroke()
            }
        }
    }

    private static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yy/MM/dd HH:mm"
        f.locale = Locale(identifier: "en_US_POSIX")
        return f
    }()
}

// MARK: - ドラッグして外へ出す

extension AfxListView: NSDraggingSource {

    /// 掴んだ行から運び出す。
    ///
    /// 掴んだ行がマーク済みならマークした全部を、そうでなければその 1 件だけを運ぶ
    /// （Finder と同じ約束）。対象を決めるのは窓側なので、ここは絵を作るだけ。
    private func beginDrag(from index: Int, with event: NSEvent) {
        guard let delegate, let model else { return }
        let urls = delegate.listView(self, dragSourcesAt: index)
        guard !urls.isEmpty else { return }

        let grabbed = rect(forIndex: index)
        let items: [NSDraggingItem] = urls.map { url in
            let item = NSDraggingItem(pasteboardWriter: url as NSURL)
            let image = dragImage(for: url)
            // 元の行の位置から飛び出させる。画面に出ていない行（送った先でマークしたもの）は
            // 掴んだ行に重ねる
            let origin = model.entries.firstIndex { $0.url == url }
                .flatMap { rect(forIndex: $0) } ?? grabbed
            item.setDraggingFrame(
                NSRect(origin: origin?.origin ?? .zero, size: image.size), contents: image)
            return item
        }

        let session = beginDraggingSession(with: items, event: event, source: self)
        session.draggingFormation = .list
    }

    /// アイコン + ファイル名の小さな絵。運んでいるものが何かを見せる
    private func dragImage(for url: URL) -> NSImage {
        let icon = NSWorkspace.shared.icon(forFile: url.path)
        let iconSide: CGFloat = 16
        let gap: CGFloat = 4
        let padding: CGFloat = 4
        let font = self.font
        let attributes: [NSAttributedString.Key: Any] = [
            .font: font, .foregroundColor: Palette.color(.textFile),
        ]
        let name = url.lastPathComponent as NSString
        let textSize = name.size(withAttributes: attributes)
        let size = NSSize(
            width: padding * 2 + iconSide + gap + ceil(textSize.width),
            height: padding * 2 + max(iconSide, ceil(textSize.height)))

        let image = NSImage(size: size)
        image.lockFocus()
        Palette.color(.accent).withAlphaComponent(0.25).setFill()
        NSBezierPath(roundedRect: NSRect(origin: .zero, size: size), xRadius: 4, yRadius: 4).fill()
        icon.draw(in: NSRect(
            x: padding, y: (size.height - iconSide) / 2, width: iconSide, height: iconSide))
        name.draw(
            at: NSPoint(x: padding + iconSide + gap, y: (size.height - textSize.height) / 2),
            withAttributes: attributes)
        image.unlockFocus()
        return image
    }

    /// 3 つとも許す。
    ///
    /// - `.generic` を入れておかないと **⌘ を押した瞬間にドロップ不可になる**。
    ///   AppKit は相手に見せるマスクを「こちらが許した集合 ∧ 修飾キーの集合」で作り、
    ///   ⌘ の集合は `.move` ではなく `.generic` だから
    /// - `.copy` は ⌥（macOS 共通の強制コピー）のため
    /// - `.move` は修飾キー無しのため。**外のアプリへ落としたときに何をするかは
    ///   受け取った側が決める**ので、ここで狭めても AfxMac の規則は押し付けられない。
    ///   Finder は同一ボリュームなら移動を選ぶので、修飾キー無しの結論だけは一致する
    func draggingSession(
        _ session: NSDraggingSession,
        sourceOperationMaskFor context: NSDraggingContext
    ) -> NSDragOperation {
        [.copy, .move, .generic]
    }
}

// MARK: - 外から受け取る

extension AfxListView {

    override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation {
        takeIncoming(from: sender)
        return updateDropTarget(sender)
    }

    override func draggingUpdated(_ sender: any NSDraggingInfo) -> NSDragOperation {
        updateDropTarget(sender)
    }

    override func draggingExited(_ sender: (any NSDraggingInfo)?) {
        clearDropTarget()
    }

    override func draggingEnded(_ sender: any NSDraggingInfo) {
        clearDropTarget()
    }

    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        defer { clearDropTarget() }
        guard let delegate,
              let (kind, destination, urls) = resolveDrop(sender) else { return false }
        delegate.listView(self, didDrop: urls, as: kind, into: destination)
        return true
    }

    /// 受けられるかを調べ、受けられるなら落とし先を光らせる
    private func updateDropTarget(_ sender: any NSDraggingInfo) -> NSDragOperation {
        guard let (kind, _, _) = resolveDrop(sender) else {
            clearDropTarget()
            return []
        }
        let row = dropRowIndex(for: sender)
        if !isDropTarget || dropRow != row {
            isDropTarget = true
            dropRow = row
            needsDisplay = true
        }
        return kind == .move ? .move : .copy
    }

    private func clearDropTarget() {
        incomingURLs = []
        incomingPaths = []
        guard isDropTarget || dropRow != nil else { return }
        isDropTarget = false
        dropRow = nil
        needsDisplay = true
    }

    private func takeIncoming(from sender: any NSDraggingInfo) {
        incomingURLs = FilePasteboard.read(from: sender.draggingPasteboard)
        incomingPaths = Set(incomingURLs.map(\.standardizedFileURL.path))
    }

    /// `draggingEntered` で取り逃していたら、その場で読み直す
    private func ensureIncoming(from sender: any NSDraggingInfo) {
        if incomingURLs.isEmpty { takeIncoming(from: sender) }
    }

    /// 「何を・どこへ・どう」の 3 つが揃わなければ受け付けない
    private func resolveDrop(
        _ sender: any NSDraggingInfo
    ) -> (kind: FileOpKind, destination: URL, urls: [URL])? {
        guard let delegate else { return nil }
        ensureIncoming(from: sender)
        let urls = incomingURLs
        guard !urls.isEmpty else { return nil }
        guard let kind = DropPlanner.kind(
            for: DropOperations(sender.draggingSourceOperationMask)) else { return nil }
        guard let destination = delegate.listView(
            self, dropDestinationAt: dropRowIndex(for: sender)) else { return nil }
        return (kind, destination, urls)
    }

    /// マウスの下がディレクトリの行ならその index。それ以外はこの窓そのものが宛先
    private func dropRowIndex(for sender: any NSDraggingInfo) -> Int? {
        guard let model else { return nil }
        let point = convert(sender.draggingLocation, from: nil)
        guard let index = entryIndex(at: point),
              model.entries.indices.contains(index) else { return nil }
        let entry = model.entries[index]
        guard entry.behavesAsDirectory else { return nil }
        // 自分の上に落としても意味が無いので、その場合は窓そのものを宛先に落とす
        ensureIncoming(from: sender)
        guard !incomingPaths.contains(entry.url.standardizedFileURL.path) else { return nil }
        return index
    }

    /// 1 行おきに背景の色合いを変える（Marta のような縞）。
    ///
    /// 色は `NSColor.alternatingContentBackgroundColors` の 2 番目を敷くだけ。
    /// **自分で色を作らない。** これは「1 行おきの地」として OS が用意している色で、
    /// ライトでもダークでも読みやすい差になるよう決められている。
    ///
    /// 縞は**列をまたいで横一直線に通す**（列ごとにずらさない）。
    /// 目で行を追うための帯なので、途中で切れると意味が薄れる。
    /// 中身の無い行にも敷いて、一覧の下端で唐突に切れないようにする。
    fileprivate func drawStripes(rows: Int, style: RowStyle, clip: NSRect) {
        guard style == .striped else { return }
        Palette.color(.bgListAlternate).setFill()

        let area = bounds.intersection(clip)
        guard !area.isEmpty else { return }
        for row in stride(from: 1, to: rows, by: 2) {
            let stripe = NSRect(
                x: bounds.minX, y: CGFloat(row) * rowHeight,
                width: bounds.width, height: rowHeight)
            let visible = stripe.intersection(area)
            if !visible.isEmpty { visible.fill() }
        }
    }

    /// 落とし先の目印。行に落とすならその行を、窓に落とすなら窓の縁を光らせる
    fileprivate func drawDropHighlight() {
        guard isDropTarget else { return }
        Palette.color(.accent).setStroke()
        if let dropRow, let rect = rect(forIndex: dropRow) {
            let path = NSBezierPath(roundedRect: rect.insetBy(dx: 1, dy: 1), xRadius: 3, yRadius: 3)
            Palette.color(.accent).withAlphaComponent(0.30).setFill()
            path.fill()
            path.lineWidth = 2
            path.stroke()
        } else {
            let path = NSBezierPath(rect: bounds.insetBy(dx: 1.5, dy: 1.5))
            path.lineWidth = 3
            path.stroke()
        }
    }
}

private extension DropOperations {
    /// AppKit のマスクを、テストできる側の言葉に置き換える
    init(_ operation: NSDragOperation) {
        var result: DropOperations = []
        if operation.contains(.copy) { result.insert(.copy) }
        if operation.contains(.move) { result.insert(.move) }
        if operation.contains(.generic) { result.insert(.generic) }
        if operation.contains(.link) { result.insert(.link) }
        self = result
    }
}
