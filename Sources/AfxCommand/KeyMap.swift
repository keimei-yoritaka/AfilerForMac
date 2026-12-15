import Foundation

/// キーマップの適用単位。
///
/// あふw にはテキストビュー・画像ビューのモードがあるが、AfxMac は内蔵ビューアを作らず
/// QuickLook と関連付けアプリに任せる方針にしたため、モードはファイラだけ（docs/PLAN.md Phase 4）。
public enum Mode: String, Sendable, Hashable, CaseIterable {
    case filer
}

/// 1 つのキーに結び付く動作。
public enum Binding: Sendable, Hashable {
    case command(CommandID)
    /// 2 ストロークの前置キー（例: `S` → sort）
    case prefix(String)
    /// 置換マクロ・外部コマンド・内部命令（Phase 5 で解釈する）
    case macro(String)
}

public struct KeyMap: Sendable {
    /// モードごとの通常テーブル
    private var tables: [Mode: [KeyChord: Binding]] = [:]
    /// モード × 前置キー名 ごとのテーブル
    private var prefixTables: [Mode: [String: [KeyChord: Binding]]] = [:]
    /// `^-[a-z0-9]` のように、修飾子は固定で本体キーだけが可変の割り当て。
    /// 26+10 個を個別に登録すると設定ファイルが読めなくなるので、まとめて 1 本で持つ。
    private var wildcards: [Mode: [(modifiers: KeyChord.Modifiers, binding: Binding)]] = [:]

    public init() {}

    /// 英数字キーをまとめて 1 つのコマンドに割り当てる。
    /// 押されたキーは `CommandContext.character` として実行側に渡る。
    public mutating func bindAlphanumerics(
        modifiers: KeyChord.Modifiers, to binding: Binding, in mode: Mode
    ) {
        wildcards[mode, default: []].append((modifiers, binding))
    }

    func wildcardBinding(for chord: KeyChord, in mode: Mode) -> Binding? {
        guard case .character(let character) = chord.key,
              character.isLetter || character.isNumber else { return nil }
        return wildcards[mode]?.first { $0.modifiers == chord.modifiers }?.binding
    }

    /// ヘルプ表示用
    public func wildcardListing(for mode: Mode) -> [(label: String, binding: Binding)] {
        (wildcards[mode] ?? []).map { entry in
            let chord = KeyChord(.character("a"), entry.modifiers)
            let prefix = String(chord.token.dropLast())
            return ("\(prefix)[a-z0-9]", entry.binding)
        }
    }

    public mutating func bind(_ chord: KeyChord, to binding: Binding, in mode: Mode) {
        tables[mode, default: [:]][chord] = binding
    }

    public mutating func bind(
        _ chord: KeyChord, to binding: Binding, in mode: Mode, under prefix: String
    ) {
        prefixTables[mode, default: [:]][prefix, default: [:]][chord] = binding
    }

    public func binding(for chord: KeyChord, in mode: Mode) -> Binding? {
        // 個別の割り当てが常に優先。ワイルドカードは取りこぼしを拾うだけ。
        tables[mode]?[chord] ?? wildcardBinding(for: chord, in: mode)
    }

    public func binding(for chord: KeyChord, in mode: Mode, under prefix: String) -> Binding? {
        prefixTables[mode]?[prefix]?[chord]
    }

    /// ヘルプ表示用。モードの全割り当てを (キー表記, 動作) で返す。
    public func listing(for mode: Mode) -> [(chord: KeyChord, binding: Binding)] {
        (tables[mode] ?? [:])
            .map { (chord: $0.key, binding: $0.value) }
            .sorted { $0.chord.token.lowercased() < $1.chord.token.lowercased() }
    }

    /// そのモードで宣言されている前置キーの名前
    public func prefixNames(for mode: Mode) -> [String] {
        (prefixTables[mode] ?? [:]).keys.sorted()
    }

    public func prefixListing(for mode: Mode, prefix: String) -> [(chord: KeyChord, binding: Binding)] {
        (prefixTables[mode]?[prefix] ?? [:])
            .map { (chord: $0.key, binding: $0.value) }
            .sorted { $0.chord.token.lowercased() < $1.chord.token.lowercased() }
    }

    /// 別のキーマップを上書きマージする（既定 → ユーザ設定 の順で適用する）
    public mutating func merge(_ other: KeyMap) {
        // まとめ割り当て（`^-[a-z0-9]` など）は**足さずに置き換える**。
        // keymap.conf には既定の一式が書き出してあるので、
        // 行を書き換えたのに古い割り当ても残る、という分かりにくさを避ける。
        for (mode, entries) in other.wildcards {
            wildcards[mode] = entries
        }
        for (mode, table) in other.tables {
            tables[mode, default: [:]].merge(table) { _, new in new }
        }
        for (mode, prefixes) in other.prefixTables {
            for (name, table) in prefixes {
                prefixTables[mode, default: [:]][name, default: [:]].merge(table) { _, new in new }
            }
        }
    }
}
