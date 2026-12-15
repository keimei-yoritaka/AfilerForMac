import AppKit

/// 下のメッセージ窓。
///
/// **選べるようにしてある**（`⌘A` で全選択、`⌘C` でコピーしたいため）。
/// ただしフォーカスがここに来ている間は、`J` や `C` といったファイラのキーが効かない
/// （文字を選ぶための窓なので、キーはこちらが受け取る）。
/// **`Esc` で一覧に戻れる**ようにして、行き止まりにならないようにする。
@MainActor
final class MessageTextView: NSTextView {

    /// `Esc` が押された。一覧へフォーカスを戻す
    var onEscape: (() -> Void)?

    override func cancelOperation(_ sender: Any?) {
        onEscape?()
    }
}
