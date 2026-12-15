import AppKit
import Quartz

/// QuickLook プレビューの出し入れ。
///
/// 内蔵ビューアは作らず、macOS 標準のプレビュー（Finder で Space を押したときのもの）に任せる。
/// 画像・PDF・テキスト・Office・動画などを OS 側が面倒を見てくれるので、
/// あふw の「別アプリを起動せずに中身を確認する」という価値だけを受け取れる。
@MainActor
enum QuickLookPreview {

    static var isVisible: Bool {
        QLPreviewPanel.sharedPreviewPanelExists() && (QLPreviewPanel.shared()?.isVisible ?? false)
    }

    static func toggle() {
        guard let panel = QLPreviewPanel.shared() else { return }
        if isVisible {
            panel.orderOut(nil)
        } else {
            panel.makeKeyAndOrderFront(nil)
        }
    }

    static func close() {
        guard isVisible else { return }
        QLPreviewPanel.shared()?.orderOut(nil)
    }

    /// カーソルが動いたら、開いているプレビューの中身も追随させる
    static func refreshIfVisible() {
        guard isVisible else { return }
        QLPreviewPanel.shared()?.reloadData()
    }
}
