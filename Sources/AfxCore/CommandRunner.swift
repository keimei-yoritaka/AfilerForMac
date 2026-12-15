import Foundation

/// メニューやキー割り当てに書かれたコマンド行を実行する。
///
/// あふw の `X`（対話的にコマンド行を打ち込む）は採用しないため、
/// 実行の入り口はメニューファイルと `keymap.conf` に**あらかじめ書いたもの**だけ。
public enum CommandRunner {

    /// シェルに渡すための引用。単引用で囲み、中の `'` だけを退避する。
    public static func quote(_ text: String) -> String {
        "'" + text.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }


    public struct Outcome: Sendable {
        public let exitCode: Int32
        public let output: String
        public var succeeded: Bool { exitCode == 0 }
    }

    /// - Parameter waitsForExit: false なら投げっぱなしにする（`&EACHNW`）
    public static func run(
        _ commandLine: String,
        workingDirectory: URL,
        waitsForExit: Bool
    ) async -> Outcome {
        await Task.detached(priority: .userInitiated) {
            let process = Process()
            // ログインシェル経由にして、ユーザの PATH をそのまま使えるようにする
            process.executableURL = URL(fileURLWithPath: "/bin/zsh")
            process.arguments = ["-lc", commandLine]
            process.currentDirectoryURL = workingDirectory

            guard waitsForExit else {
                // 完了を待たない側にパイプを繋ぐと、埋まったときに相手が止まる
                process.standardOutput = FileHandle.nullDevice
                process.standardError = FileHandle.nullDevice
                do {
                    try process.run()
                } catch {
                    return Outcome(exitCode: -1, output: error.localizedDescription)
                }
                return Outcome(exitCode: 0, output: "")
            }

            let pipe = Pipe()
            process.standardOutput = pipe
            process.standardError = pipe
            do {
                try process.run()
            } catch {
                return Outcome(exitCode: -1, output: error.localizedDescription)
            }
            // waitUntilExit より先に読み切る。順序を逆にするとパイプが埋まって止まる。
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()

            let text = String(data: data, encoding: .utf8)
                ?? String(data: data, encoding: .shiftJIS)
                ?? ""
            return Outcome(exitCode: process.terminationStatus, output: text)
        }.value
    }
}
