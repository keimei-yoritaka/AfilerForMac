import AppKit
import AfxCore

/// `Z` →「配色…」で開く色の設定画面。
///
/// **明るさごとに別々に持つ**ので、いまどちらを編集しているのかを上に出す。
/// 触っていない色は macOS 標準のまま（＝明るさの切り替えに追従する）で、
/// 見本にはその明るさで解決した既定色を出す。
@MainActor
final class ThemeSheet: NSObject {

    private let panel = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: 720, height: 420),
        styleMask: [.titled], backing: .buffered, defer: false)

    private let appearancePicker = NSSegmentedControl(
        labels: ["ライト", "ダーク"], trackingMode: .selectOne, target: nil, action: nil)

    private var store: ThemeStore?
    private var editing: Theme.Appearance = .light
    private var wells: [ThemeSlot: NSColorWell] = [:]
    /// 色見本の隣に置く 16 進の入力欄。
    ///
    /// **見本を押すだけにしない。** 色パネルは別ウィンドウなので、
    /// シートの上に重ねたときに操作が通らないことがある。
    /// ここに `#2E3942` と打てば必ず変えられるし、
    /// **いまの値が数字で見える**ので「変わったのか分からない」を防げる。
    private var fields: [ThemeSlot: NSTextField] = [:]
    private var resetButtons: [ThemeSlot: NSButton] = [:]
    private var continuation: CheckedContinuation<Void, Never>?

    func run(on parent: NSWindow, store: ThemeStore, startingAt appearance: Theme.Appearance) async {
        self.store = store
        editing = appearance
        buildLayout()
        appearancePicker.selectedSegment = appearance == .dark ? 1 : 0
        refreshWells()

        await withCheckedContinuation { continuation in
            self.continuation = continuation
            parent.beginSheet(panel)
        }
    }

    // MARK: - 組み立て

    private func buildLayout() {
        panel.title = "配色"

        appearancePicker.target = self
        appearancePicker.action = #selector(appearanceChanged)

        let caption = NSTextField(labelWithString: "編集する明るさ")
        let note = NSTextField(labelWithString:
            "触っていない色は macOS 標準のまま（明るさの切り替えに自動で追従します）。"
            + "色見本を押すか、右の欄に #RRGGBB を打ってください。× でその色だけ既定に戻ります。")
        note.font = .systemFont(ofSize: 10)
        note.textColor = .secondaryLabelColor

        let top = NSStackView(views: [caption, appearancePicker])
        top.orientation = .horizontal
        top.spacing = 8

        // 2 列に分ける。19 行を 1 列に積むと縦に長すぎる
        let left = column(for: [.text])
        let right = column(for: [.background, .other])
        let columns = NSStackView(views: [left, right])
        columns.orientation = .horizontal
        columns.alignment = .top
        columns.spacing = 28

        let openFile = NSButton(
            title: "配色ファイルを開く", target: self, action: #selector(openThemeFile))
        let resetAll = NSButton(
            title: "すべて既定に戻す", target: self, action: #selector(resetEverything))
        let close = NSButton(title: "閉じる", target: self, action: #selector(closeSheet))
        close.keyEquivalent = "\r"

        let buttons = NSStackView(views: [openFile, resetAll, NSView(), close])
        buttons.orientation = .horizontal
        buttons.spacing = 8

        let stack = NSStackView(views: [top, columns, note, buttons])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 14
        stack.edgeInsets = NSEdgeInsets(top: 20, left: 20, bottom: 20, right: 20)
        stack.translatesAutoresizingMaskIntoConstraints = false

        let content = BackgroundView()
        content.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            stack.topAnchor.constraint(equalTo: content.topAnchor),
            stack.bottomAnchor.constraint(equalTo: content.bottomAnchor),
            buttons.widthAnchor.constraint(equalTo: columns.widthAnchor),
        ])
        panel.contentView = content
        content.layoutSubtreeIfNeeded()
        panel.setContentSize(stack.fittingSize)
    }

    private func column(for groups: [ThemeSlot.Group]) -> NSStackView {
        var rows: [NSView] = []
        for group in groups {
            let heading = NSTextField(labelWithString: group.rawValue)
            heading.font = .systemFont(ofSize: 11, weight: .semibold)
            heading.textColor = .secondaryLabelColor
            rows.append(heading)
            for slot in ThemeSlot.allCases where slot.group == group {
                rows.append(row(for: slot))
            }
        }
        let stack = NSStackView(views: rows)
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 6
        return stack
    }

    private func row(for slot: ThemeSlot) -> NSView {
        let tag = ThemeSlot.allCases.firstIndex(of: slot) ?? 0

        let well = NSColorWell()
        well.target = self
        well.action = #selector(colorChanged(_:))
        well.tag = tag
        well.translatesAutoresizingMaskIntoConstraints = false
        well.widthAnchor.constraint(equalToConstant: 40).isActive = true
        well.heightAnchor.constraint(equalToConstant: 20).isActive = true
        wells[slot] = well

        let field = NSTextField(string: "")
        field.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
        field.target = self
        field.action = #selector(hexChanged(_:))
        field.tag = tag
        field.placeholderString = "既定"
        field.toolTip = "#RRGGBB で打てます。空にすると既定に戻ります"
        // Enter だけでなく、欄を離れたときにも確定する
        field.cell?.sendsActionOnEndEditing = true
        field.translatesAutoresizingMaskIntoConstraints = false
        field.widthAnchor.constraint(equalToConstant: 84).isActive = true
        fields[slot] = field

        let reset = NSButton(title: "×", target: self, action: #selector(resetOne(_:)))
        reset.bezelStyle = .accessoryBarAction
        reset.tag = tag
        reset.toolTip = "この色を既定に戻す"
        resetButtons[slot] = reset

        let label = NSTextField(labelWithString: slot.label)
        label.translatesAutoresizingMaskIntoConstraints = false
        label.widthAnchor.constraint(equalToConstant: 176).isActive = true

        let row = NSStackView(views: [well, field, label, reset])
        row.orientation = .horizontal
        row.spacing = 6
        return row
    }

    // MARK: - 反映

    private func refreshWells() {
        guard let store else { return }
        for (slot, well) in wells {
            let custom = store.isCustomized(slot, editing)
            well.color = store.swatch(slot, editing)
            resetButtons[slot]?.isEnabled = custom
            // 指定していないときは空にして placeholder（「既定」）を見せる
            fields[slot]?.stringValue = custom ? hexText(store.swatch(slot, editing)) : ""
        }
    }

    private func hexText(_ color: NSColor) -> String {
        guard let srgb = color.usingColorSpace(.sRGB) else { return "" }
        return ThemeColor(
            red: Double(srgb.redComponent), green: Double(srgb.greenComponent),
            blue: Double(srgb.blueComponent), alpha: Double(srgb.alphaComponent)).hex
    }

    /// その 1 行だけ見た目を合わせ直す
    private func refreshRow(_ slot: ThemeSlot) {
        guard let store else { return }
        let custom = store.isCustomized(slot, editing)
        wells[slot]?.color = store.swatch(slot, editing)
        fields[slot]?.stringValue = custom ? hexText(store.swatch(slot, editing)) : ""
        resetButtons[slot]?.isEnabled = custom
    }

    private func slot(for tag: Int) -> ThemeSlot? {
        ThemeSlot.allCases.indices.contains(tag) ? ThemeSlot.allCases[tag] : nil
    }

    @objc private func appearanceChanged() {
        editing = appearancePicker.selectedSegment == 1 ? .dark : .light
        refreshWells()
    }

    @objc private func colorChanged(_ sender: NSColorWell) {
        guard let store, let slot = slot(for: sender.tag) else { return }
        store.set(sender.color, for: slot, editing)
        refreshRow(slot)
        AppDelegate.shared?.applyTheme()
    }

    /// 16 進を打って変える。空 or `default` なら既定に戻す。
    @objc private func hexChanged(_ sender: NSTextField) {
        guard let store, let slot = slot(for: sender.tag) else { return }
        let text = sender.stringValue.trimmingCharacters(in: .whitespaces)

        if text.isEmpty || text.lowercased() == "default" {
            store.set(nil, for: slot, editing)
        } else if let parsed = ThemeColor(hex: text) {
            store.set(
                NSColor(srgbRed: parsed.red, green: parsed.green,
                        blue: parsed.blue, alpha: parsed.alpha),
                for: slot, editing)
        }
        // 読めない値を打たれたら、いまの値に書き戻して知らせる
        refreshRow(slot)
        AppDelegate.shared?.applyTheme()
    }

    @objc private func resetOne(_ sender: NSButton) {
        guard let store, let slot = slot(for: sender.tag) else { return }
        store.set(nil, for: slot, editing)
        refreshRow(slot)
        AppDelegate.shared?.applyTheme()
    }

    @objc private func resetEverything() {
        store?.resetAll()
        refreshWells()
        AppDelegate.shared?.applyTheme()
    }

    @objc private func openThemeFile() {
        NSWorkspace.shared.open(AppPaths.supportDirectory.appendingPathComponent("theme.conf"))
    }

    @objc private func closeSheet() {
        // 色パネルを開きっぱなしにしない
        NSColorPanel.shared.close()
        panel.sheetParent?.endSheet(panel)
        panel.orderOut(nil)
        continuation?.resume()
        continuation = nil
    }
}
