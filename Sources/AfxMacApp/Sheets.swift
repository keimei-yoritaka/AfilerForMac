import AppKit
import AfxFileOps

/// シート表示を async/await で書けるようにまとめたもの。
/// 呼ぶ側が `await Sheets.textInput(...)` と直線的に書けるので、
/// ファイル操作の流れがコールバックで分断されない。
@MainActor
enum Sheets {

    /// 1 行のテキスト入力（リネーム・ディレクトリ作成）
    /// - Parameter selectStemOnly: 拡張子を除いた部分だけを選択状態にする
    static func textInput(
        on window: NSWindow,
        title: String,
        message: String = "",
        initial: String = "",
        confirmTitle: String = "OK",
        selectStemOnly: Bool = false
    ) async -> String? {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.addButton(withTitle: confirmTitle)
        alert.addButton(withTitle: "キャンセル")

        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 360, height: 24))
        field.stringValue = initial
        field.lineBreakMode = .byTruncatingMiddle
        alert.accessoryView = field
        alert.window.initialFirstResponder = field

        let response = await beginSheet(alert, on: window) {
            guard selectStemOnly else { return }
            // **1 巡あとに選び直す。**
            // `beginSheetModal` を呼んだ直後はフィールドエディタがまだ無く、
            // あったとしても AppKit がそのあと「全選択」で上書きしてしまう。
            // ここで待たないと、拡張子まで選ばれたままになる。
            DispatchQueue.main.async {
                alert.window.makeFirstResponder(field)
                guard let editor = field.currentEditor() else { return }
                // 拡張子を選択から外すと、`.txt` を残したまま名前だけ打ち直せる。
                // 区切りの判定は複製（`_copy`）と同じものを使う
                let stem = CopyName.stem(of: initial)
                editor.selectedRange = NSRange(location: 0, length: (stem as NSString).length)
            }
        }

        guard response == .alertFirstButtonReturn else { return nil }
        let text = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }

    /// 取り返しのつかない操作の確認
    static func confirm(
        on window: NSWindow,
        title: String,
        message: String,
        confirmTitle: String,
        isDestructive: Bool
    ) async -> Bool {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.alertStyle = isDestructive ? .critical : .warning
        let confirmButton = alert.addButton(withTitle: confirmTitle)
        alert.addButton(withTitle: "キャンセル")
        if isDestructive { confirmButton.hasDestructiveAction = true }
        // 既定のフォーカスをキャンセルに置いて、Enter 連打での誤爆を防ぐ
        alert.window.initialFirstResponder = alert.buttons.last

        return await beginSheet(alert, on: window) == .alertFirstButtonReturn
    }

    /// 同名ファイルがあったときの確認
    static func conflict(on window: NSWindow, source: URL, destination: URL) async -> ConflictResponse {
        let alert = NSAlert()
        alert.messageText = "『\(destination.lastPathComponent)』は既にあります"
        alert.informativeText = """
            移動先: \(destination.deletingLastPathComponent().path)
            どうしますか？
            """
        alert.alertStyle = .warning
        alert.addButton(withTitle: "上書き")
        alert.addButton(withTitle: "別名で残す")
        alert.addButton(withTitle: "スキップ")
        alert.addButton(withTitle: "中止")
        alert.showsSuppressionButton = true
        alert.suppressionButton?.title = "以降すべてに同じ判断を使う"

        let response = await beginSheet(alert, on: window)
        let applyToAll = alert.suppressionButton?.state == .on

        let choice: ConflictChoice = switch response {
        case .alertFirstButtonReturn: .overwrite
        case .alertSecondButtonReturn: .keepBoth
        case .alertThirdButtonReturn: .skip
        default: .cancel
        }
        return ConflictResponse(choice: choice, applyToAll: applyToAll)
    }

    /// 出力先ディレクトリを選ぶ
    static func chooseDirectory(on window: NSWindow, prompt: String, startAt: URL) async -> URL? {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = true
        panel.prompt = prompt
        panel.directoryURL = startAt

        let response = await withCheckedContinuation { (continuation: CheckedContinuation<NSApplication.ModalResponse, Never>) in
            panel.beginSheetModal(for: window) { continuation.resume(returning: $0) }
        }
        return response == .OK ? panel.url : nil
    }

    /// 結果の報告
    static func report(on window: NSWindow, title: String, message: String) async {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.addButton(withTitle: "OK")
        _ = await beginSheet(alert, on: window)
    }

    private static func beginSheet(
        _ alert: NSAlert,
        on window: NSWindow,
        afterPresenting: (() -> Void)? = nil
    ) async -> NSApplication.ModalResponse {
        await withCheckedContinuation { (continuation: CheckedContinuation<NSApplication.ModalResponse, Never>) in
            alert.beginSheetModal(for: window) { continuation.resume(returning: $0) }
            afterPresenting?()
        }
    }
}
