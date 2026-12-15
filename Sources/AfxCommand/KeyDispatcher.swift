import Foundation

/// キーディスパッチャの状態（docs/keymap.md §7）
public enum DispatchState: Sendable, Hashable {
    case normal
    /// 前置キー待ち（`S` を押した直後など）
    case prefix(String)
}

public enum DispatchOutcome: Sendable, Hashable {
    case command(CommandID)
    case macro(String)
    /// 前置キーを受理し、次の 1 打を待っている
    case prefixPending(String)
    /// 前置キー待ちを解除した（未定義の打鍵 or Esc）
    case prefixCancelled
    /// 横取りせず OS / 入力欄に渡す
    case passThrough
    /// このモードに割り当てが無い
    case unbound
}

/// キー入力 → CommandID の解決を担う状態機械。
///
/// 優先順位（docs/keymap.md §7）:
///   1. IME 変換中          → 一切横取りしない
///   2. 入力状態            → 文字キーはすべて入力欄へ（Esc だけ横取り）
///   3. 前置キー待ち        → 次の 1 打を前置キーの文脈で解決
///   4. 通常状態            → キーマップを引く
///
/// UI に依存しないので単体でテストできる。
public final class KeyDispatcher {
    public var keyMap: KeyMap
    public var mode: Mode
    /// IME 変換中（NSTextInputClient.hasMarkedText）
    public var isIMEComposing: Bool = false
    /// テキスト入力欄・検索欄にフォーカスがある
    public var isInputActive: Bool = false

    public private(set) var state: DispatchState = .normal

    public init(keyMap: KeyMap, mode: Mode = .filer) {
        self.keyMap = keyMap
        self.mode = mode
    }

    public func reset() { state = .normal }

    public func dispatch(_ chord: KeyChord) -> DispatchOutcome {
        // 1. IME 変換中は何もしない
        if isIMEComposing { return .passThrough }

        // 2. 入力状態。Enter / Up / Down は入力欄の持ち主が自前で扱うため、
        //    ここでは Esc だけを横取りして中断させる。
        if isInputActive {
            if chord == KeyChord(.escape) { return .command(.modeCancel) }
            return .passThrough
        }

        // 3. 前置キー待ち
        if case .prefix(let name) = state {
            state = .normal
            if chord == KeyChord(.escape) { return .prefixCancelled }
            guard let binding = keyMap.binding(for: chord, in: mode, under: name) else {
                // あふw と同じく、未定義の打鍵は待ちを解除するだけで何も起こさない
                return .prefixCancelled
            }
            return outcome(for: binding)
        }

        // 4. 通常状態
        guard let binding = keyMap.binding(for: chord, in: mode) else { return .unbound }
        return outcome(for: binding)
    }

    private func outcome(for binding: Binding) -> DispatchOutcome {
        switch binding {
        case .command(let id): return .command(id)
        case .macro(let text): return .macro(text)
        case .prefix(let name):
            state = .prefix(name)
            return .prefixPending(name)
        }
    }
}
