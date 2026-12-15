import AppKit
import AfxCore

/// `Z` の設定画面。
/// あふw の設定ダイアログほど項目は無く、**テキストで書ける設定はファイルに任せる**方針。
/// ここには「毎日触るもの」だけを置く。
@MainActor
final class SettingsSheet: NSObject {

    private let panel = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: 560, height: 370),
        styleMask: [.titled], backing: .buffered, defer: false)

    private let editorField = NSTextField(string: "")
    private let sizeStylePicker = NSSegmentedControl(
        labels: SizeStyle.allCases.map(\.label), trackingMode: .selectOne, target: nil, action: nil)
    private let appearancePicker = NSSegmentedControl(
        labels: AppearanceMode.allCases.map(\.label),
        trackingMode: .selectOne, target: nil, action: nil)
    private let rowStylePicker = NSSegmentedControl(
        labels: RowStyle.allCases.map(\.label),
        trackingMode: .selectOne, target: nil, action: nil)
    private let iconBox = NSButton(
        checkboxWithTitle: "ファイル名の前に種別のアイコンを出す", target: nil, action: nil)
    private let hiddenBox = NSButton(
        checkboxWithTitle: "隠しファイルを表示する", target: nil, action: nil)
    private let confirmQuitBox = NSButton(
        checkboxWithTitle: "Q で終了するときに確認する", target: nil, action: nil)

    private var settings: Settings?
    private var continuation: CheckedContinuation<Void, Never>?

    func run(on parent: NSWindow, settings: Settings) async {
        self.settings = settings
        buildLayout()

        editorField.stringValue = settings.editorPath
        sizeStylePicker.selectedSegment =
            SizeStyle.allCases.firstIndex(of: settings.sizeStyle) ?? 0
        appearancePicker.selectedSegment =
            AppearanceMode.allCases.firstIndex(of: settings.appearance) ?? 0
        rowStylePicker.selectedSegment =
            RowStyle.allCases.firstIndex(of: settings.rowStyle) ?? 0
        iconBox.state = settings.showIcons ? .on : .off
        hiddenBox.state = settings.showHidden ? .on : .off
        confirmQuitBox.state = settings.confirmOnQuit ? .on : .off

        await withCheckedContinuation { continuation in
            self.continuation = continuation
            parent.beginSheet(panel)
        }
    }

    private func buildLayout() {
        panel.title = "設定"

        editorField.placeholderString = "/Applications/… .app（空なら関連付けに任せる）"
        editorField.translatesAutoresizingMaskIntoConstraints = false
        editorField.widthAnchor.constraint(equalToConstant: 380).isActive = true

        let chooseButton = NSButton(title: "選択…", target: self, action: #selector(chooseEditor))

        let editorRow = NSStackView(views: [caption("E で開くエディタ"), editorField, chooseButton])
        editorRow.orientation = .horizontal
        editorRow.spacing = 8

        let sizeRow = NSStackView(views: [caption("ファイルサイズ"), sizeStylePicker])
        sizeRow.orientation = .horizontal
        sizeRow.spacing = 8

        // 押した瞬間に切り替える。閉じるまで結果が見えないと選びようがない
        appearancePicker.target = self
        appearancePicker.action = #selector(appearanceChanged)
        let appearanceRow = NSStackView(views: [caption("画面の明るさ"), appearancePicker])
        appearanceRow.orientation = .horizontal
        appearanceRow.spacing = 8

        // 明るさと同じく、押した瞬間に後ろの一覧へ反映する
        rowStylePicker.target = self
        rowStylePicker.action = #selector(rowStyleChanged)
        let rowStyleRow = NSStackView(views: [caption("一覧の背景"), rowStylePicker])
        rowStyleRow.orientation = .horizontal
        rowStyleRow.spacing = 8

        iconBox.target = self
        iconBox.action = #selector(showIconsChanged)

        let note = NSTextField(labelWithString:
            "キー割り当て・ジャンプ先・マスク・メニューはテキストファイルで編集します（⌘⇧Z）")
        note.font = .systemFont(ofSize: 10)
        note.textColor = .secondaryLabelColor

        let themeButton = NSButton(title: "配色…", target: self, action: #selector(openTheme))
        let openFolderButton = NSButton(
            title: "設定フォルダを開く", target: self, action: #selector(openSupportFolder))
        let closeButton = NSButton(title: "閉じる", target: self, action: #selector(close))
        closeButton.keyEquivalent = "\r"

        let buttons = NSStackView(views: [themeButton, openFolderButton, NSView(), closeButton])
        buttons.orientation = .horizontal
        buttons.spacing = 8

        let stack = NSStackView(views: [
            editorRow, sizeRow, appearanceRow, rowStyleRow, iconBox, hiddenBox,
            confirmQuitBox, note, buttons,
        ])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 12
        stack.edgeInsets = NSEdgeInsets(top: 20, left: 20, bottom: 20, right: 20)
        stack.translatesAutoresizingMaskIntoConstraints = false

        // 背景を自分で塗る。NSWindow が塗ってくれるので画面上は問題ないが、
        // 塗らないビューは PaneView で一度踏んだ穴（ダークで下地が透ける）と同じ形。
        // ついでに開発用のスナップショットにも正しく写るようになる。
        let content = BackgroundView()
        content.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            stack.topAnchor.constraint(equalTo: content.topAnchor),
            stack.bottomAnchor.constraint(equalTo: content.bottomAnchor),
            buttons.widthAnchor.constraint(equalToConstant: 520),
        ])
        panel.contentView = content
        // 中身の高さに合わせる。項目を足すたびに数字を直さなくて済む
        content.layoutSubtreeIfNeeded()
        let fitting = stack.fittingSize
        panel.setContentSize(NSSize(width: max(560, fitting.width), height: fitting.height))
    }

    private func caption(_ text: String) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.alignment = .right
        label.translatesAutoresizingMaskIntoConstraints = false
        label.widthAnchor.constraint(equalToConstant: 130).isActive = true
        return label
    }

    /// 明るさだけは選んだ瞬間に当てて保存する。
    /// 「閉じる」を待つと、選んでいる最中に結果が見えない。
    @objc private func appearanceChanged() {
        guard let settings else { return }
        let index = max(0, appearancePicker.selectedSegment)
        settings.appearance = AppearanceMode.allCases[index]
        AppDelegate.shared?.applyAppearance()
    }

    @objc private func rowStyleChanged() {
        guard let settings else { return }
        settings.rowStyle = RowStyle.allCases[max(0, rowStylePicker.selectedSegment)]
        AppDelegate.shared?.applyRowStyle()
    }

    @objc private func showIconsChanged() {
        guard let settings else { return }
        settings.showIcons = iconBox.state == .on
        AppDelegate.shared?.applyShowIcons()
    }

    @objc private func chooseEditor() {
        let openPanel = NSOpenPanel()
        openPanel.canChooseFiles = true
        openPanel.canChooseDirectories = false
        openPanel.allowedContentTypes = [.application]
        openPanel.directoryURL = URL(fileURLWithPath: "/Applications")
        openPanel.beginSheetModal(for: panel) { [weak self] response in
            guard response == .OK, let url = openPanel.url else { return }
            self?.editorField.stringValue = url.path
        }
    }

    /// 色の設定はここに全部は入らない（19 項目 × 明るさ 2）ので、別のシートに分ける
    @objc private func openTheme() {
        guard let store = AppDelegate.shared?.themeStore else { return }
        let now = settings?.appearance == .light
            ? Theme.Appearance.light
            : (settings?.appearance == .dark ? .dark : ThemeStore.currentAppearance)
        Task { @MainActor in
            await ThemeSheet().run(on: panel, store: store, startingAt: now)
        }
    }

    @objc private func openSupportFolder() {
        NSWorkspace.shared.open(AppPaths.supportDirectory)
    }

    @objc private func close() {
        if let settings {
            settings.editorPath = editorField.stringValue.trimmingCharacters(in: .whitespaces)
            settings.sizeStyle = SizeStyle.allCases[max(0, sizeStylePicker.selectedSegment)]
            settings.showHidden = hiddenBox.state == .on
            settings.confirmOnQuit = confirmQuitBox.state == .on
            settings.appearance = AppearanceMode.allCases[max(0, appearancePicker.selectedSegment)]
            settings.rowStyle = RowStyle.allCases[max(0, rowStylePicker.selectedSegment)]
            settings.showIcons = iconBox.state == .on
            settings.save()
        }
        panel.sheetParent?.endSheet(panel)
        panel.orderOut(nil)
        continuation?.resume()
        continuation = nil
    }
}
