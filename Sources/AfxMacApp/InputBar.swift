import AppKit

/// 窓の下端に出る 1 行入力欄。
///
/// シートではなく埋め込みなのは、インクリメンタルサーチのように
/// **打ちながら一覧のカーソルが動く**ものを、一覧を隠さずに見せたいため。
///
/// 表示中は `KeyDispatcher.isInputActive` を立てる責任が呼び出し側にある
/// （docs/keymap.md §7 優先度 2）。
@MainActor
final class InputBar: NSView, NSTextFieldDelegate {

    private let promptLabel = NSTextField(labelWithString: "")
    private let field = NSTextField(string: "")

    private var continuation: CheckedContinuation<String?, Never>?
    private var onChange: ((String) -> Void)?
    /// ↑↓ が押されたときに呼ぶ。インクリメンタルサーチの「次の候補」用。
    private var onStep: ((Int) -> Void)?
    private var isFinished = true
    /// 隠れているときは高さ 0 にして、ファイル窓に場所を明け渡す
    private var heightConstraint: NSLayoutConstraint!

    static let activeHeight: CGFloat = 26

    var isActive: Bool { !isFinished }

    override init(frame: NSRect) {
        super.init(frame: frame)
        promptLabel.font = .monospacedSystemFont(ofSize: 12, weight: .semibold)
        promptLabel.textColor = .controlAccentColor

        field.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.delegate = self
        field.target = self
        field.action = #selector(commit)

        for view in [promptLabel, field] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        heightConstraint = heightAnchor.constraint(equalToConstant: 0)
        NSLayoutConstraint.activate([
            promptLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
            promptLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
            field.leadingAnchor.constraint(equalTo: promptLabel.trailingAnchor, constant: 8),
            field.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            field.centerYAnchor.constraint(equalTo: centerYAnchor),
            heightConstraint,
        ])
        isHidden = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ dirtyRect: NSRect) {
        // dirtyRect ではなく bounds で塗る（AfxListView と同じ理由。兄弟ビューを潰さないため）
        Palette.color(.bgColumnLabel).setFill()
        bounds.intersection(dirtyRect).fill()
    }

    /// 入力を受け取る。確定なら文字列、`Esc` なら nil。
    func run(
        prompt: String,
        initial: String = "",
        onChange: ((String) -> Void)? = nil,
        onStep: ((Int) -> Void)? = nil
    ) async -> String? {
        self.onChange = onChange
        self.onStep = onStep
        isFinished = false

        promptLabel.stringValue = prompt
        field.stringValue = initial
        isHidden = false
        heightConstraint.constant = Self.activeHeight
        window?.makeFirstResponder(field)
        field.currentEditor()?.selectedRange = NSRange(location: (initial as NSString).length, length: 0)

        return await withCheckedContinuation { continuation in
            self.continuation = continuation
        }
    }

    var text: String { field.stringValue }

    @objc private func commit() { finish(with: field.stringValue) }

    private func finish(with value: String?) {
        guard !isFinished else { return }
        isFinished = true
        isHidden = true
        heightConstraint.constant = 0
        onChange = nil
        onStep = nil
        continuation?.resume(returning: value)
        continuation = nil
    }

    // MARK: - NSTextFieldDelegate

    func controlTextDidChange(_ notification: Notification) {
        onChange?(field.stringValue)
    }

    func control(_ control: NSControl, textView: NSTextView,
                 doCommandBy selector: Selector) -> Bool {
        switch selector {
        case #selector(NSResponder.cancelOperation(_:)):
            finish(with: nil)
            return true
        case #selector(NSResponder.moveUp(_:)):
            onStep?(-1)
            return true
        case #selector(NSResponder.moveDown(_:)):
            onStep?(1)
            return true
        case #selector(NSResponder.insertNewline(_:)):
            finish(with: field.stringValue)
            return true
        default:
            return false
        }
    }
}
