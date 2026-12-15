import Foundation

/// 色を変えられる場所。
///
/// **ここに無い色は変えられない。** 増やすときは、描画側で
/// `theme.color(.xxx)` を通すところまで一緒にやること
/// （スロットだけ足しても何も起きない）。
public enum ThemeSlot: String, Sendable, CaseIterable {
    // ── 文字色 ──
    case textFile = "text.file"
    case textDirectory = "text.directory"
    case textDimmed = "text.dimmed"
    case textCursor = "text.cursor"
    case textPath = "text.path"
    case textColumnLabel = "text.columnLabel"
    case textStatus = "text.status"
    case textMessage = "text.message"
    // ── 背景色 ──
    case bgList = "bg.list"
    case bgListAlternate = "bg.listAlternate"
    case bgCursorActive = "bg.cursorActive"
    case bgCursorInactive = "bg.cursorInactive"
    case bgMarked = "bg.marked"
    case bgPathActive = "bg.pathActive"
    case bgPathInactive = "bg.pathInactive"
    case bgColumnLabel = "bg.columnLabel"
    case bgStatus = "bg.status"
    case bgMessage = "bg.message"
    // ── その他 ──
    case lineSeparator = "line.separator"
    case accent = "accent"

    /// 設定画面に出す名前
    public var label: String {
        switch self {
        case .textFile: "ファイル名"
        case .textDirectory: "フォルダ名"
        case .textDimmed: ".. と隠しファイル"
        case .textCursor: "カーソル行の文字"
        case .textPath: "パス帯（パンくず）"
        case .textColumnLabel: "ラベル行の文字"
        case .textStatus: "ステータス行"
        case .textMessage: "メッセージ窓の文字"
        case .bgList: "一覧の地"
        case .bgListAlternate: "縞の 1 行おき"
        case .bgCursorActive: "カーソル行（操作中の窓）"
        case .bgCursorInactive: "カーソル行（もう片方）"
        case .bgMarked: "マークした行"
        case .bgPathActive: "パス帯（操作中の窓）"
        case .bgPathInactive: "パス帯（もう片方）"
        case .bgColumnLabel: "ラベル行の地"
        case .bgStatus: "ステータス行の地"
        case .bgMessage: "メッセージ窓の地"
        case .lineSeparator: "仕切り線"
        case .accent: "強調（ドロップ先の枠など）"
        }
    }

    public enum Group: String, Sendable, CaseIterable {
        case text = "文字色"
        case background = "背景色"
        case other = "その他"
    }

    public var group: Group {
        switch self {
        case .textFile, .textDirectory, .textDimmed, .textCursor,
             .textPath, .textColumnLabel, .textStatus, .textMessage:
            .text
        case .bgList, .bgListAlternate, .bgCursorActive, .bgCursorInactive,
             .bgMarked, .bgPathActive, .bgPathInactive, .bgColumnLabel, .bgStatus, .bgMessage:
            .background
        case .lineSeparator, .accent:
            .other
        }
    }
}

/// `#RRGGBB` / `#RRGGBBAA` で書ける色。
///
/// AppKit に依存しないので単体でテストできる。`NSColor` への変換は UI 側の仕事。
public struct ThemeColor: Sendable, Equatable {
    public let red: Double
    public let green: Double
    public let blue: Double
    public let alpha: Double

    public init(red: Double, green: Double, blue: Double, alpha: Double = 1) {
        self.red = red
        self.green = green
        self.blue = blue
        self.alpha = alpha
    }

    /// `#RRGGBB` `#RRGGBBAA` `#RGB` を受ける。`#` は省略可。
    public init?(hex text: String) {
        var digits = text.trimmingCharacters(in: .whitespaces)
        if digits.hasPrefix("#") { digits.removeFirst() }
        guard digits.allSatisfy(\.isHexDigit) else { return nil }

        func value(_ slice: Substring) -> Double {
            Double(UInt8(slice, radix: 16) ?? 0) / 255
        }

        switch digits.count {
        case 3:
            // #RGB は #RRGGBB の略記
            let expanded = digits.flatMap { [$0, $0] }
            let s = String(expanded)
            self.init(red: value(s.prefix(2)),
                      green: value(s.dropFirst(2).prefix(2)),
                      blue: value(s.dropFirst(4).prefix(2)))
        case 6:
            self.init(red: value(digits.prefix(2)),
                      green: value(digits.dropFirst(2).prefix(2)),
                      blue: value(digits.dropFirst(4).prefix(2)))
        case 8:
            self.init(red: value(digits.prefix(2)),
                      green: value(digits.dropFirst(2).prefix(2)),
                      blue: value(digits.dropFirst(4).prefix(2)),
                      alpha: value(digits.dropFirst(6).prefix(2)))
        default:
            return nil
        }
    }

    /// 書き戻す形。透明度が 1 なら `#RRGGBB`、そうでなければ `#RRGGBBAA`。
    public var hex: String {
        func byte(_ value: Double) -> Int { Int((min(1, max(0, value)) * 255).rounded()) }
        let base = String(format: "#%02X%02X%02X", byte(red), byte(green), byte(blue))
        return alpha >= 1 ? base : base + String(format: "%02X", byte(alpha))
    }
}

/// 明るさごとの配色。
///
/// **書かなかった色は OS 標準のまま**（`nil` が返る）。
/// 全部指定しないと使えない、という作りにはしない。
/// そうしないと 1 か所だけ変えたい人が 19 個ぜんぶ埋める羽目になり、
/// しかもライト / ダークの追従が壊れる。
public struct Theme: Sendable, Equatable {

    public enum Appearance: String, Sendable, CaseIterable {
        case light, dark
    }

    private var colors: [Appearance: [ThemeSlot: ThemeColor]]

    public init() {
        colors = [.light: [:], .dark: [:]]
    }

    public func color(_ slot: ThemeSlot, _ appearance: Appearance) -> ThemeColor? {
        colors[appearance]?[slot]
    }

    public mutating func set(_ color: ThemeColor?, for slot: ThemeSlot, _ appearance: Appearance) {
        colors[appearance, default: [:]][slot] = color
    }

    public var isEmpty: Bool {
        colors.values.allSatisfy(\.isEmpty)
    }

    // MARK: - ファイル

    /// `theme.conf` を読む。
    ///
    /// **`#` はコメントだが、行頭にあるときだけ**。
    /// 色の値そのものが `#1E1E1E` なので、行の途中の `#` を落とすと値が消える。
    public static func parse(_ text: String) -> Theme {
        var theme = Theme()
        var appearance: Appearance = .light

        for rawLine in text.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("#") { continue }

            if line.hasPrefix("["), line.hasSuffix("]") {
                let name = String(line.dropFirst().dropLast())
                if let found = Appearance(rawValue: name.lowercased()) { appearance = found }
                continue
            }
            guard let equals = line.firstIndex(of: "=") else { continue }
            let key = line[line.startIndex..<equals].trimmingCharacters(in: .whitespaces)
            let value = line[line.index(after: equals)...].trimmingCharacters(in: .whitespaces)
            guard let slot = ThemeSlot(rawValue: key) else { continue }
            // `default` と書いたら「OS 標準に戻す」
            if value.lowercased() == "default" {
                theme.set(nil, for: slot, appearance)
            } else if let color = ThemeColor(hex: value) {
                theme.set(color, for: slot, appearance)
            }
        }
        return theme
    }

    public func serialized(header: String = "") -> String {
        var lines: [String] = header.isEmpty ? [] : [header]
        for appearance in Appearance.allCases {
            lines.append("")
            lines.append("[\(appearance.rawValue)]")
            for slot in ThemeSlot.allCases {
                if let color = color(slot, appearance) {
                    lines.append("\(slot.rawValue) = \(color.hex)")
                } else {
                    // 書いていない項目も見えるようにしておく。何が指定できるか分かる
                    lines.append("# \(slot.rawValue) = default    # \(slot.label)")
                }
            }
        }
        return lines.joined(separator: "\n") + "\n"
    }
}
