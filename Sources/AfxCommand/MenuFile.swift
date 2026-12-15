import Foundation

/// あふw の `.mnu` に相当するメニュー定義。AfxMac では拡張子を `.menu`、文字コードを UTF-8 とする。
///
/// ```
/// afx コピーメニュー
/// "C 逆窓にコピー"   &COPYTO "$O"
/// "エディタで開く"    open -a TextEdit "$P/$F"
/// ;----- コメント
/// "========"        &NOP
/// ;L="左キーで開くメニュー.menu"
/// ;R="右キーで開くメニュー.menu"
/// ```
public struct MenuFile: Sendable, Equatable {

    public struct Item: Sendable, Equatable {
        /// メニューに表示する文字列
        public let label: String
        /// 選んだときに実行するもの。内部命令か外部コマンド行。
        public let action: String

        /// 旧・頭文字選択のためのキー。いまのメニューは行の位置で振るので使っていない
        public var key: Character? { label.first.map { Character($0.lowercased()) } }

        public init(label: String, action: String) {
            self.label = label
            self.action = action
        }
    }

    public var title: String
    public var items: [Item]
    /// `←` `→` で切り替える隣のメニュー
    public var leftMenu: String?
    public var rightMenu: String?

    public init(title: String, items: [Item], leftMenu: String? = nil, rightMenu: String? = nil) {
        self.title = title
        self.items = items
        self.leftMenu = leftMenu
        self.rightMenu = rightMenu
    }

    public struct Issue: Sendable, Equatable, CustomStringConvertible {
        public let line: Int
        public let text: String
        public let reason: String
        public var description: String { "\(line) 行目: \(reason) — \(text)" }
    }

    public struct Result: Sendable {
        public var menu: MenuFile
        public var issues: [Issue]
    }

    public static func parse(_ source: String) -> Result {
        var title = "メニュー"
        var items: [Item] = []
        var issues: [Issue] = []
        var leftMenu: String?
        var rightMenu: String?
        var sawHeader = false

        for (offset, rawLine) in source.components(separatedBy: .newlines).enumerated() {
            let lineNumber = offset + 1
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.isEmpty { continue }

            // 1 行目は "afx <タイトル>"
            if !sawHeader {
                sawHeader = true
                if line.lowercased().hasPrefix("afx") {
                    let rest = line.dropFirst(3).trimmingCharacters(in: .whitespaces)
                    if !rest.isEmpty { title = rest }
                    continue
                }
                issues.append(Issue(line: lineNumber, text: line,
                                    reason: "1 行目は afx で始めてください"))
                // 見出しが無くても続きは読む
            }

            if line.hasPrefix(";") {
                // ;L= / ;R= は隣のメニューの指定。それ以外はただのコメント。
                let body = line.dropFirst().trimmingCharacters(in: .whitespaces)
                if body.hasPrefix("L=") { leftMenu = unquote(String(body.dropFirst(2))) }
                if body.hasPrefix("R=") { rightMenu = unquote(String(body.dropFirst(2))) }
                continue
            }

            guard line.hasPrefix("\"") else {
                issues.append(Issue(line: lineNumber, text: line,
                                    reason: "表示文字列を \" で囲ってください"))
                continue
            }
            let afterQuote = line.dropFirst()
            guard let close = afterQuote.firstIndex(of: "\"") else {
                issues.append(Issue(line: lineNumber, text: line, reason: "\" が閉じていません"))
                continue
            }
            let label = String(afterQuote[afterQuote.startIndex..<close])
            let action = afterQuote[afterQuote.index(after: close)...]
                .trimmingCharacters(in: .whitespaces)

            if action.isEmpty {
                issues.append(Issue(line: lineNumber, text: line, reason: "命令がありません"))
                continue
            }
            items.append(Item(label: label, action: action))
        }

        return Result(
            menu: MenuFile(title: title, items: items, leftMenu: leftMenu, rightMenu: rightMenu),
            issues: issues)
    }

    private static func unquote(_ text: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard trimmed.count >= 2, trimmed.hasPrefix("\""), trimmed.hasSuffix("\"") else { return trimmed }
        return String(trimmed.dropFirst().dropLast())
    }
}
