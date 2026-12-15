import AfxCore
import Foundation

/// あふw の置換マクロ（`$F` `$P` `$MF` など）を展開する。
///
/// **単体の値（`$F` `$P` など）は素のまま**展開し、引用符は付けない。
/// あふw のメニューファイルが `"$P\$F"` のように**書き手が引用符を付ける**前提の
/// 記法だからで、ここで自動的に囲うと二重引用になってしまう。
/// 一方、**複数値（`$MS` `$MF` `$MO`）は 1 つずつ引用符で囲って並べる**。
/// 空白を含むファイル名が普通にある macOS では、囲わないと必ず壊れるため。
public enum MacroExpander {

    public enum Failure: Error, Equatable, CustomStringConvertible {
        /// `$MO` で逆窓にマークが無かった。あふw と同じくコマンド自体を取り消す。
        case cancelledByEmptyMark(String)
        case unknownMacro(String)

        public var description: String {
            switch self {
            case .cancelledByEmptyMark(let name):
                "\(name): 逆窓にマークがないため取り消しました"
            case .unknownMacro(let text):
                "不明なマクロ: \(text)"
            }
        }
    }

    public static func expand(_ template: String, in context: MacroContext) throws -> String {
        var output = ""
        var rest = Substring(template)

        while let dollar = rest.firstIndex(of: "$") {
            output += rest[rest.startIndex..<dollar]
            rest = rest[rest.index(after: dollar)...]

            if rest.isEmpty { output += "$"; break }

            // $$ は $ そのもの
            if rest.first == "$" {
                output += "$"
                rest = rest.dropFirst()
                continue
            }

            // $V"NAME" 環境変数
            if rest.hasPrefix("V\"") {
                let body = rest.dropFirst(2)
                guard let close = body.firstIndex(of: "\"") else {
                    throw Failure.unknownMacro("$V\"…\" が閉じていません")
                }
                let name = String(body[body.startIndex..<close])
                output += ProcessInfo.processInfo.environment[name] ?? ""
                rest = body[body.index(after: close)...]
                continue
            }

            // 長いものから順に見る（$MS を $M と誤って切らないため）
            let (replacement, length) = try substitute(rest, context: context)
            output += replacement
            rest = rest.dropFirst(length)
        }
        output += rest
        return output
    }

    private static func substitute(
        _ rest: Substring, context: MacroContext
    ) throws -> (String, Int) {
        func list(_ items: [String]) -> String {
            items.map(quote).joined(separator: " ")
        }

        if rest.hasPrefix("MS") { return (list(context.markedNames), 2) }
        if rest.hasPrefix("MF") { return (list(context.markedPaths), 2) }
        if rest.hasPrefix("MO") {
            guard !context.oppositeMarkedPaths.isEmpty else {
                throw Failure.cancelledByEmptyMark("$MO")
            }
            return (list(context.oppositeMarkedPaths), 2)
        }
        // 小文字の m は「無ければ空文字」。取り消さない。
        if rest.hasPrefix("mO") { return (list(context.oppositeMarkedPaths), 2) }

        guard let first = rest.first else { return ("$", 0) }
        switch first {
        case "F": return (context.cursorName, 1)
        case "W": return ((context.cursorName as NSString).deletingPathExtension, 1)
        case "E": return ((context.cursorName as NSString).pathExtension, 1)
        case "P": return (context.selfPath, 1)
        case "O": return (context.oppositePath, 1)
        case "L": return (context.leftPath, 1)
        case "R": return (context.rightPath, 1)
        case "~": return (context.supportPath, 1)
        default:
            throw Failure.unknownMacro("$\(first)")
        }
    }

    /// シェルに渡すための引用
    public static func quote(_ text: String) -> String { CommandRunner.quote(text) }
}
