import AppKit
import AfxCore
import AfxFileOps

/// 一括リネームのシート（`c-s-R`）。
/// 置換モードと連番モードを持ち、確定前に必ずプレビューを見せる。
@MainActor
final class BatchRenameSheet: NSObject {

    private let panel = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: 560, height: 460),
        styleMask: [.titled], backing: .buffered, defer: false
    )

    private let modePicker = NSSegmentedControl(
        labels: ["置換", "連番"], trackingMode: .selectOne, target: nil, action: nil)

    private let findField = NSTextField(string: "")
    private let replaceField = NSTextField(string: "")
    private let caseSensitiveBox = NSButton(checkboxWithTitle: "大文字・小文字を区別する", target: nil, action: nil)
    private let includeExtBox = NSButton(checkboxWithTitle: "拡張子も置換の対象にする", target: nil, action: nil)

    private let prefixField = NSTextField(string: "")
    private let suffixField = NSTextField(string: "")
    private let startField = NSTextField(string: "1")
    private let stepField = NSTextField(string: "1")
    private let digitsField = NSTextField(string: "3")

    private let previewView = NSTextView()
    private let okButton = NSButton(title: "実行", target: nil, action: nil)

    private var replaceRow: NSStackView!
    private var numberRow: NSStackView!

    private var names: [String] = []
    private var existingNames: Set<String> = []
    private var continuation: CheckedContinuation<[BatchRename.Pair]?, Never>?

    /// 決定された組を返す。キャンセルなら nil。
    func run(on parent: NSWindow, names: [String], existingNames: Set<String>) async -> [BatchRename.Pair]? {
        self.names = names
        self.existingNames = existingNames
        buildLayout()
        refreshPreview()

        return await withCheckedContinuation { continuation in
            self.continuation = continuation
            parent.beginSheet(panel)
        }
    }

    // MARK: - レイアウト

    private func buildLayout() {
        panel.title = "一括リネーム"

        modePicker.selectedSegment = 0
        modePicker.target = self
        modePicker.action = #selector(inputChanged)

        for field in [findField, replaceField, prefixField, suffixField, startField, stepField, digitsField] {
            field.target = self
            field.action = #selector(inputChanged)
            field.delegate = self
        }
        for box in [caseSensitiveBox, includeExtBox] {
            box.target = self
            box.action = #selector(inputChanged)
        }
        caseSensitiveBox.state = .on

        replaceRow = form([
            ("検索する文字列", findField),
            ("置き換える文字列", replaceField),
        ], extras: [caseSensitiveBox, includeExtBox])

        numberRow = form([
            ("先頭に付ける文字列", prefixField),
            ("末尾に付ける文字列", suffixField),
            ("開始番号", startField),
            ("増分", stepField),
            ("桁数", digitsField),
        ], extras: [])
        numberRow.isHidden = true

        previewView.isEditable = false
        previewView.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
        previewView.textContainerInset = NSSize(width: 6, height: 6)
        let scroll = NSScrollView()
        scroll.documentView = previewView
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder
        scroll.translatesAutoresizingMaskIntoConstraints = false

        okButton.target = self
        okButton.action = #selector(okPressed)
        okButton.keyEquivalent = "\r"
        let cancelButton = NSButton(title: "キャンセル", target: self, action: #selector(cancelPressed))
        cancelButton.keyEquivalent = "\u{1b}"

        let buttons = NSStackView(views: [NSView(), cancelButton, okButton])
        buttons.orientation = .horizontal
        buttons.spacing = 8

        let stack = NSStackView(views: [modePicker, replaceRow, numberRow, scroll, buttons])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 12
        stack.edgeInsets = NSEdgeInsets(top: 16, left: 20, bottom: 16, right: 20)
        stack.translatesAutoresizingMaskIntoConstraints = false

        let content = NSView()
        content.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            stack.topAnchor.constraint(equalTo: content.topAnchor),
            stack.bottomAnchor.constraint(equalTo: content.bottomAnchor),
            scroll.widthAnchor.constraint(equalToConstant: 520),
            scroll.heightAnchor.constraint(equalToConstant: 220),
            buttons.widthAnchor.constraint(equalToConstant: 520),
        ])
        panel.contentView = content
        panel.initialFirstResponder = findField
    }

    private func form(_ rows: [(String, NSTextField)], extras: [NSButton]) -> NSStackView {
        var views: [NSView] = []
        for (label, field) in rows {
            let caption = NSTextField(labelWithString: label)
            caption.alignment = .right
            caption.translatesAutoresizingMaskIntoConstraints = false
            caption.widthAnchor.constraint(equalToConstant: 160).isActive = true
            field.translatesAutoresizingMaskIntoConstraints = false
            field.widthAnchor.constraint(equalToConstant: 340).isActive = true

            let row = NSStackView(views: [caption, field])
            row.orientation = .horizontal
            row.spacing = 8
            views.append(row)
        }
        views.append(contentsOf: extras)

        let stack = NSStackView(views: views)
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 6
        return stack
    }

    // MARK: - プレビュー

    private var currentPairs: [BatchRename.Pair] {
        if modePicker.selectedSegment == 0 {
            return BatchRename.plan(names: names, replace: BatchRename.ReplaceOptions(
                find: findField.stringValue,
                replace: replaceField.stringValue,
                caseSensitive: caseSensitiveBox.state == .on,
                includeExtension: includeExtBox.state == .on
            ))
        }
        return BatchRename.plan(names: names, number: BatchRename.NumberOptions(
            prefix: prefixField.stringValue,
            suffix: suffixField.stringValue,
            start: Int(startField.stringValue) ?? 1,
            step: Int(stepField.stringValue) ?? 1,
            digits: Int(digitsField.stringValue) ?? 3,
            keepExtension: true
        ))
    }

    @objc private func inputChanged() {
        let isReplace = modePicker.selectedSegment == 0
        replaceRow.isHidden = !isReplace
        numberRow.isHidden = isReplace
        refreshPreview()
    }

    private func refreshPreview() {
        let pairs = currentPairs
        let issues = BatchRename.validate(pairs, existingNames: existingNames)
        let changed = pairs.filter(\.isChanged)

        var lines: [String] = []
        if !issues.isEmpty {
            lines.append("⚠︎ このままでは実行できません")
            lines.append(contentsOf: issues.map { "   \($0)" })
            lines.append("")
        }
        lines.append("変更: \(changed.count) 件 / 対象 \(pairs.count) 件")
        lines.append(String(repeating: "─", count: 60))
        let width = pairs.map(\.oldName).map(TextFit.width).max() ?? 0
        for pair in pairs {
            let mark = pair.isChanged ? "→" : "  "
            lines.append("\(TextFit.pad(pair.oldName, to: width)) \(mark) \(pair.isChanged ? pair.newName : "")")
        }

        previewView.string = lines.joined(separator: "\n")
        okButton.isEnabled = issues.isEmpty && !changed.isEmpty
    }

    // MARK: - 終了

    @objc private func okPressed() { finish(with: currentPairs.filter(\.isChanged)) }
    @objc private func cancelPressed() { finish(with: nil) }

    private func finish(with pairs: [BatchRename.Pair]?) {
        panel.sheetParent?.endSheet(panel)
        panel.orderOut(nil)
        continuation?.resume(returning: pairs)
        continuation = nil
    }
}

extension BatchRenameSheet: NSTextFieldDelegate {
    func controlTextDidChange(_ notification: Notification) { refreshPreview() }
}
