import Foundation

/// `&` で始まる内部命令。あふw の記法をそのまま受ける。
public enum InternalCommand: Sendable, Equatable {

    /// `&EACH [-LRPO] <command>` — マークした 1 件ずつにカーソルを合わせて順に実行する
    case each(switches: EachSwitches, command: String, waitsForExit: Bool)
    /// `&MENU <path>` — メニューファイルを開く
    case menu(path: String)
    /// `&COPYTO <path>` / `&MOVETO <path>`。`!` なら出力先を対話で選ぶ
    case copyTo(destination: Destination)
    case moveTo(destination: Destination)
    /// 履歴から選んでコピー / 移動
    case copyToHistory
    case moveToHistory
    /// `&SENDKEY <chord>` — 別のキー割り当てを発行する
    case sendKey(String)
    /// 何もしない。メニューの区切り行に使う
    case nop

    public enum Destination: Sendable, Equatable {
        case path(String)
        /// `!` — 実行時にダイアログで選ぶ
        case ask
    }

    /// `&EACH` 実行後にどの窓を読み直すか
    public struct EachSwitches: OptionSet, Sendable, Equatable {
        public let rawValue: Int
        public init(rawValue: Int) { self.rawValue = rawValue }

        public static let selfPane = EachSwitches(rawValue: 1 << 0)   // P
        public static let opposite = EachSwitches(rawValue: 1 << 1)   // O
        public static let left = EachSwitches(rawValue: 1 << 2)       // L
        public static let right = EachSwitches(rawValue: 1 << 3)      // R
    }

    public enum ParseError: Error, Equatable, CustomStringConvertible {
        case unknown(String)
        case missingArgument(String)

        public var description: String {
            switch self {
            case .unknown(let name): "不明な内部命令: \(name)"
            case .missingArgument(let name): "\(name) に引数がありません"
            }
        }
    }

    /// `&` で始まる行を解釈する。`&` で始まらなければ nil（外部コマンドとして扱う）。
    public static func parse(_ text: String) throws -> InternalCommand? {
        let line = text.trimmingCharacters(in: .whitespaces)
        guard line.hasPrefix("&") else { return nil }

        let body = String(line.dropFirst())
        let name = body.prefix(while: { !$0.isWhitespace }).uppercased()
        let argument = body
            .dropFirst(name.count)
            .trimmingCharacters(in: .whitespaces)

        switch name {
        case "NOP":
            return .nop
        case "MENU":
            guard !argument.isEmpty else { throw ParseError.missingArgument("&MENU") }
            return .menu(path: unquote(argument))
        case "SENDKEY":
            guard !argument.isEmpty else { throw ParseError.missingArgument("&SENDKEY") }
            return .sendKey(unquote(argument))
        case "COPYHIS":
            return .copyToHistory
        case "MOVEHIS":
            return .moveToHistory
        case "COPYTO", "MOVETO":
            guard !argument.isEmpty else { throw ParseError.missingArgument("&\(name)") }
            let destination: Destination = argument == "!" ? .ask : .path(unquote(argument))
            return name == "COPYTO" ? .copyTo(destination: destination) : .moveTo(destination: destination)
        case "EACH", "EACHNW":
            var switches = EachSwitches()
            var command = argument
            if command.hasPrefix("-") {
                let flags = command.prefix(while: { !$0.isWhitespace }).dropFirst()
                for flag in flags.uppercased() {
                    switch flag {
                    case "P": switches.insert(.selfPane)
                    case "O": switches.insert(.opposite)
                    case "L": switches.insert(.left)
                    case "R": switches.insert(.right)
                    default: break
                    }
                }
                command = String(command.dropFirst(flags.count + 1))
                    .trimmingCharacters(in: .whitespaces)
            }
            guard !command.isEmpty else { throw ParseError.missingArgument("&\(name)") }
            return .each(switches: switches, command: command, waitsForExit: name == "EACH")
        default:
            throw ParseError.unknown("&\(name)")
        }
    }

    private static func unquote(_ text: String) -> String {
        guard text.count >= 2, text.hasPrefix("\""), text.hasSuffix("\"") else { return text }
        return String(text.dropFirst().dropLast())
    }
}
