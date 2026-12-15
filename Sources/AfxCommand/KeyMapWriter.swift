import Foundation

/// キーマップを `keymap.conf` の書式に落とす。
///
/// 初回に置く雛形へ**既定の割り当てをそのまま書き出す**ために使う。
/// 手で書き写すと本体とずれるので、必ず `DefaultKeyMap` から生成する。
public enum KeyMapWriter {

    /// 見出しの並び。前から順に、当てはまるコマンドを拾っていく。
    private static let categories: [(label: String, prefixes: [String])] = [
        ("カーソル移動", ["cursor."]),
        ("ディレクトリ移動・実行", ["nav.", "exec.", "history."]),
        ("窓の操作", ["pane.", "message.", "window.", "splitter.", "sync."]),
        ("ジャンプ", ["jump.", "favorite."]),
        ("検索・絞り込み", ["find.", "mask.", "web."]),
        ("マーク", ["mark."]),
        ("ファイル操作", ["dir.", "copy.", "move.", "delete.", "trash.", "rename"]),
        ("クリップボード", ["clipboard."]),
        ("ソート（1 キーのもの）", ["sort."]),
        ("圧縮・展開", ["pack.", "unpack."]),
        ("情報・パス", ["size.", "info.", "path."]),
        ("メニュー・外部ツール", ["menu.", "tool."]),
        ("比較・小物", ["compare.", "tools."]),
        ("表示", ["font.", "view."]),
        ("窓の状態の保存", ["session."]),
        ("エディタ・ランチャ・設定", ["editor.", "launcher.", "settings"]),
        ("アプリ全体", ["app.", "help", "mode."]),
    ]

    public static func conf(for map: KeyMap, mode: Mode = .filer) -> String {
        // CommandID の宣言順に並べると、機能のまとまりがそのまま順序になる
        let rank = Dictionary(
            uniqueKeysWithValues: CommandID.allCases.enumerated().map { ($1, $0) })

        var normal: [(chord: KeyChord, id: CommandID)] = []
        var macros: [(chord: KeyChord, text: String)] = []
        var prefixDeclarations: [(chord: KeyChord, name: String)] = []

        for item in map.listing(for: mode) {
            switch item.binding {
            case .command(let id): normal.append((item.chord, id))
            case .macro(let text): macros.append((item.chord, text))
            case .prefix(let name): prefixDeclarations.append((item.chord, name))
            }
        }

        var lines = ["[\(mode.rawValue)]"]
        var used = Set<CommandID>()

        for category in categories {
            let entries = normal
                .filter { entry in
                    !used.contains(entry.id)
                        && category.prefixes.contains { entry.id.rawValue.hasPrefix($0) }
                }
                .sorted { (rank[$0.id] ?? 0, $0.chord.token) < (rank[$1.id] ?? 0, $1.chord.token) }
            guard !entries.isEmpty else { continue }
            used.formUnion(entries.map(\.id))

            lines.append("")
            lines.append("# ── \(category.label) ──")
            lines.append(contentsOf: aligned(entries.map { ($0.chord.token, $0.id.rawValue) }))
        }

        // どの見出しにも入らなかったもの（コマンドを増やしたのに分類し忘れた場合）
        let rest = normal.filter { !used.contains($0.id) }
        if !rest.isEmpty {
            lines.append("")
            lines.append("# ── その他 ──")
            lines.append(contentsOf: aligned(rest.map { ($0.chord.token, $0.id.rawValue) }))
        }

        // 2 ストローク。前置キーの宣言を先に置かないと、続く行が解釈できない。
        for name in map.prefixNames(for: mode) {
            guard let declaration = prefixDeclarations.first(where: {
                if case .prefix(let n) = map.binding(for: $0.chord, in: mode) { return n == name }
                return false
            }) else { continue }

            let entries = map.prefixListing(for: mode, prefix: name).compactMap {
                item -> (String, String)? in
                guard case .command(let id) = item.binding else { return nil }
                return ("\(declaration.chord.token) \(item.chord.token)", id.rawValue)
            }
            lines.append("")
            lines.append("# ── 2 ストローク（\(name)）──")
            lines.append(contentsOf: aligned([(declaration.chord.token, "@prefix \(name)")] + entries))
        }

        // 英数字キーのまとめ割り当て
        let wildcards = map.wildcardListing(for: mode).compactMap { item -> (String, String)? in
            guard case .command(let id) = item.binding else { return nil }
            return (item.label, id.rawValue)
        }
        if !wildcards.isEmpty {
            lines.append("")
            lines.append("# ── 英数字キーをまとめて ──")
            lines.append(contentsOf: aligned(wildcards))
        }

        if !macros.isEmpty {
            lines.append("")
            lines.append("# ── マクロ・外部コマンド ──")
            lines.append(contentsOf: aligned(macros.map { ($0.chord.token, $0.text) }))
        }

        return lines.joined(separator: "\n") + "\n"
    }

    /// `=` の位置をそろえる
    private static func aligned(_ pairs: [(String, String)]) -> [String] {
        let width = pairs.map(\.0.count).max() ?? 0
        return pairs.map { pair in
            pair.0.padding(toLength: max(width, pair.0.count), withPad: " ", startingAt: 0)
                + " = " + pair.1
        }
    }
}
