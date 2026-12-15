import AppKit
import AfxFileOps

/// コピー・移動の進捗シート。
/// 実処理はバックグラウンドで動くので、ここは表示と「中止」ボタンだけを持つ。
@MainActor
final class ProgressSheet: NSObject {

    private let panel: NSWindow
    private let titleLabel = NSTextField(labelWithString: "")
    private let detailLabel = NSTextField(labelWithString: "")
    private let bar = NSProgressIndicator()

    private var parent: NSWindow?
    private var onCancel: (() -> Void)?

    /// ごく短い操作でシートが一瞬だけ光るのを避けるため、表示を少し遅らせる
    private var presentWorkItem: DispatchWorkItem?
    private var isPresented = false

    override init() {
        panel = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 420, height: 130),
            styleMask: [.titled], backing: .buffered, defer: false
        )
        super.init()

        titleLabel.font = .systemFont(ofSize: 13, weight: .semibold)
        detailLabel.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
        detailLabel.textColor = .secondaryLabelColor
        detailLabel.lineBreakMode = .byTruncatingMiddle

        bar.isIndeterminate = true
        bar.style = .bar
        bar.minValue = 0
        bar.maxValue = 1

        let cancelButton = NSButton(title: "中止", target: self, action: #selector(cancelPressed))
        cancelButton.keyEquivalent = "\u{1b}"   // Esc

        let stack = NSStackView(views: [titleLabel, bar, detailLabel, cancelButton])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 8
        stack.edgeInsets = NSEdgeInsets(top: 16, left: 20, bottom: 16, right: 20)
        stack.translatesAutoresizingMaskIntoConstraints = false

        let content = NSView()
        content.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            stack.topAnchor.constraint(equalTo: content.topAnchor),
            stack.bottomAnchor.constraint(equalTo: content.bottomAnchor),
            bar.widthAnchor.constraint(equalToConstant: 380),
            detailLabel.widthAnchor.constraint(equalToConstant: 380),
        ])
        panel.contentView = content
    }

    func begin(on parent: NSWindow, title: String, onCancel: @escaping () -> Void) {
        self.parent = parent
        self.onCancel = onCancel
        titleLabel.stringValue = title
        detailLabel.stringValue = "準備しています…"
        bar.isIndeterminate = true
        bar.startAnimation(nil)

        // 一瞬で終わる操作ではシートを出さない
        let work = DispatchWorkItem { [weak self] in
            guard let self, !self.isPresented else { return }
            self.isPresented = true
            parent.beginSheet(self.panel)
        }
        presentWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: work)
    }

    func update(_ progress: OperationProgress) {
        if progress.total > 0 {
            bar.isIndeterminate = false
            bar.doubleValue = progress.fraction
            detailLabel.stringValue = "\(progress.completed) / \(progress.total)  \(progress.currentName)"
        } else {
            detailLabel.stringValue = progress.currentName
        }
    }

    func end() {
        presentWorkItem?.cancel()
        presentWorkItem = nil
        bar.stopAnimation(nil)
        guard isPresented else { return }
        isPresented = false
        parent?.endSheet(panel)
        panel.orderOut(nil)
    }

    @objc private func cancelPressed() {
        detailLabel.stringValue = "中止しています…"
        onCancel?()
    }
}
