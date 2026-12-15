import AppKit
import AfxCommand
import AfxCore

/// キーボードで選ぶポップアップメニュー。
/// ジャンプ先・履歴・ボリューム・マスク・検索結果に共通で使う。
///
/// **上から順に `0` `1` … `9` `a` `b` … のショートカット**が振られ、それを打つと即決定する
/// （`J` `0` の 2 ストローク）。以前はラベルの先頭 1 文字で選ぶ作りだったが、
/// 位置で決まる方が「何番目か」を目で数えるだけで済み、ラベルの付け方にも縛られない。
/// `s-Enter` で選ぶと「逆窓で開く」。
@MainActor
final class AfxMenu: NSObject, NSTableViewDataSource, NSTableViewDelegate {

    struct Item {
        let label: String
        /// ラベルの後ろに淡く添えるもの（行き先のパスなど）。空なら出さない
        let detail: String
        /// 行の先頭に出す絵。無ければ絵の欄ごと詰める
        let icon: NSImage?

        init(label: String, detail: String = "", icon: NSImage? = nil) {
            self.label = label
            self.detail = detail
            self.icon = icon
        }
    }

    /// `←` `→` で隣のメニューへ渡り歩くための指示
    enum Neighbour { case none, left, right }

    struct Selection {
        let index: Int
        /// `s-Enter` で選んだ
        let wantsOpposite: Bool
        /// 項目ではなく隣のメニューが選ばれた
        let neighbour: Neighbour

        init(index: Int, wantsOpposite: Bool = false, neighbour: Neighbour = .none) {
            self.index = index
            self.wantsOpposite = wantsOpposite
            self.neighbour = neighbour
        }
    }

    private let panel = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: 420, height: 200),
        styleMask: [.titled], backing: .buffered, defer: false)
    private let titleLabel = NSTextField(labelWithString: "")
    private let tableView = MenuTableView()
    private var items: [Item] = []
    private var continuation: CheckedContinuation<Selection?, Never>?

    func run(on parent: NSWindow, title: String, items: [Item],
             initialIndex: Int = 0) async -> Selection? {
        self.items = items
        buildLayout(title: title, parent: parent)
        if items.indices.contains(initialIndex) {
            tableView.selectRowIndexes([initialIndex], byExtendingSelection: false)
            tableView.scrollRowToVisible(initialIndex)
        }

        return await withCheckedContinuation { continuation in
            self.continuation = continuation
            parent.beginSheet(panel)
            panel.makeFirstResponder(tableView)
        }
    }

    // MARK: - 見た目

    static let rowHeight: CGFloat = 22
    static let iconSide: CGFloat = 16
    /// 左右の余白と、欄と欄の間
    static let padding: CGFloat = 10
    static let gap: CGFloat = 8

    /// 添え書きを削ってでもラベルに残す幅
    static let minimumLabelWidth: CGFloat = 90

    static var labelFont: NSFont { .systemFont(ofSize: 12) }
    static var detailFont: NSFont { .systemFont(ofSize: 11) }
    static var keyFont: NSFont { .monospacedSystemFont(ofSize: 11, weight: .medium) }

    private func buildLayout(title: String, parent: NSWindow) {
        panel.title = title

        // シートには題名バーが出ないので、題名は中に置く（Marta と同じ）
        titleLabel.stringValue = title
        titleLabel.font = .systemFont(ofSize: 12, weight: .semibold)
        // 描画の外で色を代入するので、窓の明るさを当ててから引く
        // （そうしないと間違った側（ライト / ダーク）の指定を拾う）
        let appearance = parent.effectiveAppearance
        appearance.performAsCurrentDrawingAppearance {
            titleLabel.textColor = Palette.color(.textColumnLabel)
        }
        titleLabel.alignment = .center
        titleLabel.translatesAutoresizingMaskIntoConstraints = false

        tableView.dataSource = self
        tableView.delegate = self
        tableView.headerView = nil
        tableView.rowHeight = Self.rowHeight
        tableView.style = .plain
        tableView.intercellSpacing = NSSize(width: 0, height: 0)
        tableView.allowsEmptySelection = false
        tableView.target = self
        tableView.doubleAction = #selector(chooseCurrent)
        tableView.onChoose = { [weak self] opposite in self?.choose(opposite: opposite) }
        tableView.onCancel = { [weak self] in self?.finish(with: nil) }
        tableView.onQuickKey = { [weak self] character in self?.selectByKey(character) }
        // 一覧と同じキーでカーソルが動くように、同じキー割り当てを見る。
        // `keymap.conf` で cursor.up を変えたら、この窓でもそれで動く。
        tableView.keyMap = AppDelegate.shared?.keyMap
        tableView.onCursorCommand = { [weak self] id in self?.moveCursor(id) ?? false }
        tableView.onNeighbour = { [weak self] side in
            self?.finish(with: Selection(index: 0, neighbour: side))
        }

        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("main"))
        column.resizingMask = .autoresizingMask
        tableView.addTableColumn(column)

        let scroll = NSScrollView()
        scroll.documentView = tableView
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.borderType = .noBorder
        scroll.drawsBackground = false
        scroll.translatesAutoresizingMaskIntoConstraints = false

        let hint = NSTextField(labelWithString:
            "Enter 決定 / ⇧Enter 逆窓 / 右端の数字で即決定 / ↑↓ 移動（回り込み）/ Esc 中止")
        hint.font = .systemFont(ofSize: 10)
        appearance.performAsCurrentDrawingAppearance {
            hint.textColor = Palette.color(.textDimmed)
        }
        hint.alignment = .center
        hint.translatesAutoresizingMaskIntoConstraints = false

        let separator = HairlineView()

        let content = BackgroundView()
        for view in [titleLabel, separator, scroll, hint] as [NSView] {
            content.addSubview(view)
        }
        NSLayoutConstraint.activate([
            titleLabel.topAnchor.constraint(equalTo: content.topAnchor, constant: 8),
            titleLabel.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: Self.padding),
            titleLabel.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -Self.padding),

            separator.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 7),
            separator.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            separator.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            separator.heightAnchor.constraint(equalToConstant: HairlineView.thickness),

            scroll.topAnchor.constraint(equalTo: separator.bottomAnchor),
            scroll.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: content.trailingAnchor),

            hint.topAnchor.constraint(equalTo: scroll.bottomAnchor, constant: 5),
            hint.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: Self.padding),
            hint.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -Self.padding),
            hint.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -6),
        ])
        panel.contentView = content
        panel.setContentSize(preferredSize(in: parent))
    }

    /// 中身に合わせた大きさ。**固定サイズにしない** —
    /// 3 行のメニューに 420pt の高さを使うと間が抜けて見える。
    private func preferredSize(in parent: NSWindow) -> NSSize {
        let labelFont = Self.labelFont
        let detailFont = Self.detailFont
        let keyFont = Self.keyFont

        func width(_ text: String, _ font: NSFont) -> CGFloat {
            (text as NSString).size(withAttributes: [.font: font]).width
        }

        let keyColumn = width("W", keyFont) + Self.gap
        var widest: CGFloat = 0
        for item in items {
            var row = Self.padding + Self.iconSide + Self.gap
            row += ceil(width(item.label, labelFont))
            if !item.detail.isEmpty { row += Self.gap + ceil(width(item.detail, detailFont)) }
            row += keyColumn + Self.padding
            widest = max(widest, row)
        }
        widest = max(widest, ceil(width(panel.title, .systemFont(ofSize: 12, weight: .semibold))) + 60)

        // 題名 + 仕切り + 行 + ヒント + 余白
        let chrome: CGFloat = 8 + 17 + 7 + HairlineView.thickness + 5 + 14 + 6
        let rows = CGFloat(max(1, items.count)) * Self.rowHeight

        let frame = parent.frame
        return NSSize(
            width: min(max(360, widest), max(360, frame.width - 120)),
            height: min(chrome + rows, max(200, frame.height - 160)))
    }

    // MARK: - 選択

    /// 一覧と同じ規則でカーソルを動かす。
    ///
    /// - 1 行移動（`cursor.up` / `cursor.down`）は**端で回り込む**
    /// - ページ送りと先頭/末尾は**端で止まる**
    ///
    /// どちらも `PaneModel` の `moveCursorWrapping` / `moveCursor` と同じ振る舞い。
    /// - Returns: 受け取ったら true
    private func moveCursor(_ id: CommandID) -> Bool {
        guard !items.isEmpty else { return false }
        let count = items.count
        let current = max(0, tableView.selectedRow)
        let page = max(1, Int(tableView.visibleRect.height / Self.rowHeight))

        let next: Int
        switch id {
        case .cursorUp: next = CursorMath.wrapped(current, by: -1, count: count)
        case .cursorDown: next = CursorMath.wrapped(current, by: 1, count: count)
        case .cursorPageUp: next = CursorMath.clamped(current, by: -page, count: count)
        case .cursorPageDown: next = CursorMath.clamped(current, by: page, count: count)
        case .cursorTop: next = 0
        case .cursorBottom: next = count - 1
        default: return false
        }
        select(next)
        return true
    }

    private func select(_ index: Int) {
        guard items.indices.contains(index) else { return }
        tableView.selectRowIndexes([index], byExtendingSelection: false)
        tableView.scrollRowToVisible(index)
    }

    private func selectByKey(_ character: Character) {
        guard let index = MenuShortcut.index(of: character),
              items.indices.contains(index) else { return }
        select(index)
        choose(opposite: false)
    }

    @objc private func chooseCurrent() { choose(opposite: false) }

    private func choose(opposite: Bool) {
        let row = tableView.selectedRow
        guard items.indices.contains(row) else { return }
        finish(with: Selection(index: row, wantsOpposite: opposite))
    }

    private func finish(with selection: Selection?) {
        panel.sheetParent?.endSheet(panel)
        panel.orderOut(nil)
        continuation?.resume(returning: selection)
        continuation = nil
    }

    // MARK: - テーブル

    func numberOfRows(in tableView: NSTableView) -> Int { items.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let identifier = NSUserInterfaceItemIdentifier("cell")
        let cell = tableView.makeView(withIdentifier: identifier, owner: self) as? MenuRowView
            ?? {
                let made = MenuRowView()
                made.identifier = identifier
                return made
            }()
        cell.configure(items[row], shortcut: MenuShortcut.character(at: row))
        return cell
    }
}

/// メニュー 1 行の描画。
///
/// `[絵] ラベル … 添え書き  ショートカット` の順に置く。
/// **ショートカットは右端**（Marta と同じ）。左に置くとラベルの頭が揃わず、
/// 目で名前を追いにくい。
@MainActor
private final class MenuRowView: NSTableCellView {

    private var item: AfxMenu.Item?
    private var shortcut: Character?

    override var isFlipped: Bool { true }

    func configure(_ item: AfxMenu.Item, shortcut: Character?) {
        self.item = item
        self.shortcut = shortcut
        needsDisplay = true
    }

    /// 選択行かどうかで文字色を変える
    private var isSelectedRow: Bool {
        guard let row = superview as? NSTableRowView else { return false }
        return row.isSelected
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let item else { return }
        let selected = isSelectedRow
        let labelColor: NSColor = selected ? Palette.color(.textCursor) : Palette.color(.textFile)
        let dimColor: NSColor = selected
            ? Palette.color(.textCursor).withAlphaComponent(0.75)
            : Palette.color(.textDimmed)

        let padding = AfxMenu.padding
        let gap = AfxMenu.gap
        let side = AfxMenu.iconSide

        var x = padding
        if let icon = item.icon {
            let rect = NSRect(
                x: x, y: ((bounds.height - side) / 2).rounded(), width: side, height: side)
            // 反転ビューなので respectFlipped を忘れない（付けないと絵が上下逆になる）
            icon.draw(in: rect, from: .zero, operation: .sourceOver,
                      fraction: 1.0, respectFlipped: true, hints: nil)
        }
        x += side + gap

        // ショートカットは右端に固定
        var rightEdge = bounds.maxX - padding
        if let shortcut {
            let attributes: [NSAttributedString.Key: Any] = [
                .font: AfxMenu.keyFont, .foregroundColor: dimColor,
            ]
            let text = String(shortcut) as NSString
            let size = text.size(withAttributes: attributes)
            text.draw(at: NSPoint(x: rightEdge - size.width,
                                  y: ((bounds.height - size.height) / 2).rounded()),
                      withAttributes: attributes)
            rightEdge -= size.width + gap
        }

        // 添え書きはその左に、入るぶんだけ
        if !item.detail.isEmpty {
            let attributes: [NSAttributedString.Key: Any] = [
                .font: AfxMenu.detailFont, .foregroundColor: dimColor,
            ]
            let available = rightEdge - x - AfxMenu.minimumLabelWidth
            if available > 20 {
                let fitted = TextFit.truncateMiddle(item.detail, fitting: available) {
                    ($0 as NSString).size(withAttributes: attributes).width
                }
                let text = fitted as NSString
                let size = text.size(withAttributes: attributes)
                text.draw(at: NSPoint(x: rightEdge - size.width,
                                      y: ((bounds.height - size.height) / 2).rounded()),
                          withAttributes: attributes)
                rightEdge -= size.width + gap
            }
        }

        let attributes: [NSAttributedString.Key: Any] = [
            .font: AfxMenu.labelFont, .foregroundColor: labelColor,
        ]
        let fitted = TextFit.truncateMiddle(item.label, fitting: max(20, rightEdge - x)) {
            ($0 as NSString).size(withAttributes: attributes).width
        }
        let text = fitted as NSString
        let size = text.size(withAttributes: attributes)
        text.draw(at: NSPoint(x: x, y: ((bounds.height - size.height) / 2).rounded()),
                  withAttributes: attributes)
    }
}

/// Enter / Esc / ショートカットキーを自前で捌くテーブル。
@MainActor
private final class MenuTableView: NSTableView {
    var onChoose: ((Bool) -> Void)?
    var onCancel: (() -> Void)?
    var onQuickKey: ((Character) -> Void)?
    var onNeighbour: ((AfxMenu.Neighbour) -> Void)?
    /// 一覧と同じキー割り当て。カーソル移動だけをここで拾う
    var keyMap: KeyMap?
    var onCursorCommand: ((CommandID) -> Bool)?

    /// キー割り当てを引いて、カーソル移動なら処理する。
    /// **カーソル移動以外は素通りさせる** — たとえば `0` は一覧では
    /// 「保存した状態の一覧」だが、この窓では 1 行目のショートカットとして使いたい。
    private func handleAsCursorCommand(_ event: NSEvent) -> Bool {
        guard let keyMap, let chord = KeyEventTranslator.chord(from: event),
              case .command(let id)? = keyMap.binding(for: chord, in: .filer) else { return false }
        return onCursorCommand?(id) ?? false
    }

    /// ⌘ を含むキー（既定の `c-Up` / `c-Down` など）はこちらに来る
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard window?.firstResponder === self else { return false }
        return handleAsCursorCommand(event)
    }

    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 36, 76:   // Return / テンキー Enter
            onChoose?(event.modifierFlags.contains(.shift))
            return
        case 53:       // Esc
            onCancel?()
            return
        case 123:      // ←
            onNeighbour?(.left)
            return
        case 124:      // →
            onNeighbour?(.right)
            return
        default:
            break
        }

        // ↑↓ やページ送りは、一覧と同じキー割り当てで動かす（端で回り込む）
        if handleAsCursorCommand(event) { return }
        // 修飾なしの 1 文字なら行のショートカットとして扱う
        if !event.modifierFlags.contains(.command),
           !event.modifierFlags.contains(.control),
           let characters = event.charactersIgnoringModifiers,
           characters.count == 1,
           let character = characters.first,
           character.isLetter || character.isNumber {
            onQuickKey?(character)
            return
        }
        super.keyDown(with: event)
    }
}
