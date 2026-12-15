import Foundation

/// `keymap.conf` のパーサ（docs/keymap.md §8）。
///
/// ```
/// [filer]
/// c-s-C = copy.background
/// S     = @prefix sort
/// S S   = sort.size
/// F7    = &EACH sips ...
/// ```
public enum KeymapParser {
    public struct Issue: Sendable, Hashable, CustomStringConvertible {
        public let line: Int
        public let text: String
        public let reason: String
        public var description: String { "\(line) 行目: \(reason) — \(text)" }
    }

    public struct Result: Sendable {
        public var keyMap: KeyMap
        public var issues: [Issue]
    }

    public static func parse(_ source: String) -> Result {
        var map = KeyMap()
        var issues: [Issue] = []
        var mode: Mode = .filer

        for (offset, rawLine) in source.components(separatedBy: .newlines).enumerated() {
            let lineNumber = offset + 1
            let line = stripComment(rawLine).trimmingCharacters(in: .whitespaces)
            if line.isEmpty { continue }

            // [section]
            if line.hasPrefix("["), line.hasSuffix("]") {
                let name = String(line.dropFirst().dropLast()).trimmingCharacters(in: .whitespaces)
                guard let parsed = Mode(rawValue: name.lowercased()) else {
                    issues.append(Issue(line: lineNumber, text: line, reason: "不明なモード"))
                    continue
                }
                mode = parsed
                continue
            }

            guard let equals = separatorIndex(in: line) else {
                issues.append(Issue(line: lineNumber, text: line, reason: "'=' がありません"))
                continue
            }
            let lhs = line[line.startIndex..<equals].trimmingCharacters(in: .whitespaces)
            let rhs = line[line.index(after: equals)...].trimmingCharacters(in: .whitespaces)

            if lhs.isEmpty || rhs.isEmpty {
                issues.append(Issue(line: lineNumber, text: line, reason: "左辺か右辺が空です"))
                continue
            }

            // 左辺は 1 個（通常）か 2 個（前置キー配下）のキー表記
            let tokens = lhs.split(whereSeparator: \.isWhitespace).map(String.init)
            guard tokens.count <= 2 else {
                issues.append(Issue(line: lineNumber, text: line, reason: "キーは 2 つまでです"))
                continue
            }

            let binding = parseBinding(rhs)

            // `^-[a-z0-9]` のように、英数字キーをまとめて 1 つのコマンドに割り当てる書き方
            if tokens.count == 1, let modifiers = wildcardModifiers(tokens[0]) {
                map.bindAlphanumerics(modifiers: modifiers, to: binding, in: mode)
                continue
            }

            let chords: [KeyChord]
            do {
                chords = try tokens.map { try KeyChord.parse($0) }
            } catch {
                issues.append(Issue(line: lineNumber, text: line, reason: "\(error)"))
                continue
            }

            if chords.count == 1 {
                map.bind(chords[0], to: binding, in: mode)
            } else {
                // "S S = sort.size" — 1 つ目は前置キーの表記そのもの
                map.bind(chords[1], to: binding, in: mode, under: prefixName(for: chords[0], in: map, mode: mode))
            }
        }

        return Result(keyMap: map, issues: issues)
    }

    /// キーと動作を分ける `=` の位置。
    ///
    /// 単純に最初の `=` で切ると、`c-=`（キー自体が `=`）のような割り当てが壊れる。
    /// **空白に続く `=`** を区切りとみなし、見つからなければ最初の `=` に戻る。
    private static func separatorIndex(in line: String) -> String.Index? {
        var previous: Character?
        for index in line.indices {
            if line[index] == "=", previous?.isWhitespace == true { return index }
            previous = line[index]
        }
        return line.firstIndex(of: "=")
    }

    /// `^-[a-z0-9]` なら修飾子を返す。そうでなければ nil。
    private static func wildcardModifiers(_ token: String) -> KeyChord.Modifiers? {
        guard let split = try? KeyChord.splitModifiers(token),
              split.body.lowercased() == "[a-z0-9]" else { return nil }
        return split.modifiers
    }

    private static func parseBinding(_ rhs: String) -> Binding {
        if rhs.hasPrefix("@prefix") {
            let name = rhs.dropFirst("@prefix".count).trimmingCharacters(in: .whitespaces)
            return .prefix(name.isEmpty ? "default" : name)
        }
        if let id = CommandID.named(rhs) { return .command(id) }
        return .macro(rhs)
    }

    /// `S S = ...` の左端キーから前置キー名を引く。宣言済みでなければキー表記をそのまま名前にする。
    private static func prefixName(for chord: KeyChord, in map: KeyMap, mode: Mode) -> String {
        if case .prefix(let name)? = map.binding(for: chord, in: mode) { return name }
        return chord.token
    }

    /// 行末コメント。マクロ中の `#` を壊さないよう、空白に続く `#` だけを落とす。
    private static func stripComment(_ line: String) -> String {
        if line.hasPrefix("#") { return "" }
        if let range = line.range(of: " #") { return String(line[line.startIndex..<range.lowerBound]) }
        return line
    }
}
