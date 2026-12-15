import Foundation
import Testing
@testable import AfxCore

@Suite("外部コマンドの実行")
struct CommandRunnerTests {

    private func sandbox() throws -> URL {
        let url = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("AfxRunner-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    @Test("標準出力を受け取る")
    func capturesOutput() async throws {
        let box = try sandbox(); defer { try? FileManager.default.removeItem(at: box) }
        let outcome = await CommandRunner.run("echo hello", workingDirectory: box, waitsForExit: true)
        #expect(outcome.succeeded)
        #expect(outcome.output.trimmingCharacters(in: .whitespacesAndNewlines) == "hello")
    }

    @Test("標準エラーも同じ流れで受け取る")
    func capturesStandardError() async throws {
        let box = try sandbox(); defer { try? FileManager.default.removeItem(at: box) }
        let outcome = await CommandRunner.run(
            "echo oops 1>&2", workingDirectory: box, waitsForExit: true)
        #expect(outcome.output.contains("oops"))
    }

    @Test("失敗した終了コードが返る")
    func reportsExitCode() async throws {
        let box = try sandbox(); defer { try? FileManager.default.removeItem(at: box) }
        let outcome = await CommandRunner.run("exit 3", workingDirectory: box, waitsForExit: true)
        #expect(!outcome.succeeded)
        #expect(outcome.exitCode == 3)
    }

    @Test("カレントディレクトリが渡した窓の場所になる")
    func runsInTheGivenDirectory() async throws {
        let box = try sandbox(); defer { try? FileManager.default.removeItem(at: box) }
        let outcome = await CommandRunner.run("pwd", workingDirectory: box, waitsForExit: true)
        // /var と /private/var のような差を吸収する
        #expect(outcome.output.contains(box.lastPathComponent))
    }

    @Test("空白を含むファイル名でも壊れない")
    func handlesSpacesInNames() async throws {
        let box = try sandbox(); defer { try? FileManager.default.removeItem(at: box) }
        let name = "a b c.txt"
        let file = box.appendingPathComponent(name)
        try Data("x".utf8).write(to: file)

        let command = "cat " + CommandRunner.quote(file.path)
        let outcome = await CommandRunner.run(command, workingDirectory: box, waitsForExit: true)

        #expect(outcome.succeeded, "引用が効いていない: \(command) / \(outcome.output)")
        #expect(outcome.output == "x")
    }

    @Test("完了を待たない実行はすぐ返る")
    func doesNotWait() async throws {
        let box = try sandbox(); defer { try? FileManager.default.removeItem(at: box) }
        let started = Date()
        let outcome = await CommandRunner.run("sleep 5", workingDirectory: box, waitsForExit: false)
        #expect(outcome.succeeded)
        #expect(Date().timeIntervalSince(started) < 2, "待ってしまっている")
    }

    @Test("存在しないコマンドでも落ちない")
    func missingCommand() async throws {
        let box = try sandbox(); defer { try? FileManager.default.removeItem(at: box) }
        let outcome = await CommandRunner.run(
            "afxmac-no-such-command", workingDirectory: box, waitsForExit: true)
        #expect(!outcome.succeeded)
    }
}
