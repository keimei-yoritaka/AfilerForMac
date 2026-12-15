import Foundation

/// 名前を持つ特殊キー。
public enum NamedKey: String, Sendable, Hashable, CaseIterable {
    case enter, backspace, tab, space, escape, forwardDelete
    case up, down, left, right
    case home, end, pageUp, pageDown
    case f1, f2, f3, f4, f5, f6, f7, f8, f9, f10, f11, f12

    /// 設定ファイルでの表記（docs/keymap.md §1）
    public var token: String {
        switch self {
        case .enter: "Enter"
        case .backspace: "BS"
        case .tab: "Tab"
        case .space: "Space"
        case .escape: "Esc"
        case .forwardDelete: "Del"
        case .up: "Up"
        case .down: "Down"
        case .left: "Left"
        case .right: "Right"
        case .home: "Home"
        case .end: "End"
        case .pageUp: "PgUp"
        case .pageDown: "PgDn"
        default: rawValue.uppercased()   // F1..F12
        }
    }

    static let byToken: [String: NamedKey] = {
        var map: [String: NamedKey] = [:]
        for key in NamedKey.allCases { map[key.token.lowercased()] = key }
        // 別名
        map["return"] = .enter
        map["bs"] = .backspace
        map["backspace"] = .backspace
        map["delete"] = .backspace
        map["escape"] = .escape
        map["pagedown"] = .pageDown
        map["pageup"] = .pageUp
        return map
    }()
}

/// 1 打分のキー。
///
/// 本体キーは **US 配列の刻印（修飾なしの文字）** で保持する。
/// 例: `*` は `s-8`、`:` は `s-;` として表現される（docs/keymap.md §1）。
public struct KeyChord: Sendable, Hashable {
    public struct Modifiers: OptionSet, Sendable, Hashable {
        public let rawValue: Int
        public init(rawValue: Int) { self.rawValue = rawValue }

        public static let command = Modifiers(rawValue: 1 << 0)   // c-  ⌘
        public static let shift   = Modifiers(rawValue: 1 << 1)   // s-  ⇧
        public static let option  = Modifiers(rawValue: 1 << 2)   // a-  ⌥
        public static let control = Modifiers(rawValue: 1 << 3)   // ^-  ⌃
    }

    public enum Key: Sendable, Hashable {
        /// US 配列の刻印（英字は小文字で保持）
        case character(Character)
        case named(NamedKey)
    }

    public let modifiers: Modifiers
    public let key: Key

    public init(_ key: Key, _ modifiers: Modifiers = []) {
        self.key = key
        self.modifiers = modifiers
    }

    public init(_ character: Character, _ modifiers: Modifiers = []) {
        self.init(.character(Character(character.lowercased())), modifiers)
    }

    public init(_ named: NamedKey, _ modifiers: Modifiers = []) {
        self.init(.named(named), modifiers)
    }
}

// MARK: - パース / 表記

extension KeyChord {
    public enum ParseError: Error, CustomStringConvertible {
        case empty
        case unknownModifier(String)
        case unknownKey(String)

        public var description: String {
            switch self {
            case .empty: "キー指定が空です"
            case .unknownModifier(let m): "不明な修飾子: \(m)"
            case .unknownKey(let k): "不明なキー: \(k)"
            }
        }
    }

    /// 先頭の修飾子（`c-` `s-` `a-` `^-`）を切り出して、残りと一緒に返す。
    ///
    /// キー本体そのものが `-` の場合を食い潰さないよう、残りが 1 文字以下になったら打ち切る。
    public static func splitModifiers(_ text: String) throws -> (modifiers: Modifiers, body: String) {
        var modifiers: Modifiers = []
        var rest = Substring(text.trimmingCharacters(in: .whitespaces))

        while rest.count > 2 {
            let prefix = rest.prefix(2)
            guard prefix.last == "-" else { break }
            switch prefix.first {
            case "c": modifiers.insert(.command)
            case "s": modifiers.insert(.shift)
            case "a": modifiers.insert(.option)
            case "^": modifiers.insert(.control)
            default: throw ParseError.unknownModifier(String(prefix))
            }
            rest = rest.dropFirst(2)
        }
        return (modifiers, String(rest))
    }

    /// `c-s-C` `a-Up` `s-8` `^-a` などをパースする。修飾子の順序は問わない。
    public static func parse(_ text: String) throws -> KeyChord {
        let raw = text.trimmingCharacters(in: .whitespaces)
        guard !raw.isEmpty else { throw ParseError.empty }

        let (modifiers, body) = try splitModifiers(raw)
        if let named = NamedKey.byToken[body.lowercased()] {
            return KeyChord(.named(named), modifiers)
        }
        guard body.count == 1, let ch = body.first else { throw ParseError.unknownKey(body) }
        return KeyChord(.character(Character(ch.lowercased())), modifiers)
    }

    /// 設定ファイル表記に戻す（正準順: c- s- a- ^-）
    public var token: String {
        var out = ""
        if modifiers.contains(.command) { out += "c-" }
        if modifiers.contains(.shift) { out += "s-" }
        if modifiers.contains(.option) { out += "a-" }
        if modifiers.contains(.control) { out += "^-" }
        switch key {
        case .character(let c): out += String(c)
        case .named(let n): out += n.token
        }
        return out
    }

    /// ⌘⇧C のような人間向け表記
    public var displayString: String {
        var out = ""
        if modifiers.contains(.control) { out += "⌃" }
        if modifiers.contains(.option) { out += "⌥" }
        if modifiers.contains(.shift) { out += "⇧" }
        if modifiers.contains(.command) { out += "⌘" }
        switch key {
        case .character(let c): out += String(c).uppercased()
        case .named(let n): out += n.token
        }
        return out
    }
}
