import Foundation
import Testing
@testable import AfxCommand
@testable import AfxCore

/// リポジトリの `examples/` は `Scripts/dump-examples.sh` が生成する。
///
/// 手で書き写すと本体とずれる（`keymap.conf` を手書きしない、という約束と同じ理由）。
/// ここで**中身が既定と一致すること**を固定しておかないと、
/// キーを 1 つ足すたびに example が静かに古くなる。
@Suite("examples/ が既定と一致している")
struct ExampleFilesTests {

    /// テストファイルの位置からリポジトリの根を求める
    private static var repositoryRoot: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()   // AfxCommandTests
            .deletingLastPathComponent()   // Tests
            .deletingLastPathComponent()   // リポジトリの根
    }

    private static var examples: URL { repositoryRoot.appendingPathComponent("examples") }

    private struct ExampleMissing: Error, CustomStringConvertible {
        let name: String
        var description: String {
            "examples/\(name) がありません。./Scripts/dump-examples.sh を走らせてください"
        }
    }

    private static func read(_ name: String) throws -> String {
        let url = examples.appendingPathComponent(name)
        guard let text = try? String(contentsOf: url, encoding: .utf8) else {
            throw ExampleMissing(name: name)
        }
        return text
    }

    @Test("初回起動が作るファイルが一式そろっている")
    func allFilesArePresent() throws {
        for name in ["keymap.conf", "settings.conf", "places.conf", "patterns.conf",
                     "launcher.menu", "command.menu", "afxtest.menu"] {
            let text = try Self.read(name)
            #expect(!text.isEmpty, "examples/\(name) が空")
        }
    }

    @Test("example の keymap.conf は 1 行残らず読める")
    func keymapParsesCleanly() throws {
        let result = KeymapParser.parse(try Self.read("keymap.conf"))
        #expect(result.issues.isEmpty,
                "読めない行: \(result.issues.map(\.description))")
    }

    /// これが落ちたら `./Scripts/dump-examples.sh` を走らせる。
    /// 「キーを足したのに example が古い」を検出するための本命。
    @Test("example の keymap.conf は既定キーマップそのもの")
    func keymapMatchesDefaults() throws {
        let parsed = KeymapParser.parse(try Self.read("keymap.conf")).keyMap
        let defaults = DefaultKeyMap.make()

        for item in defaults.listing(for: .filer) {
            #expect(parsed.binding(for: item.chord, in: .filer) == item.binding,
                    "\(item.chord.token) が examples/keymap.conf と食い違う — ./Scripts/dump-examples.sh を走らせてください")
        }
        #expect(parsed.listing(for: .filer).count == defaults.listing(for: .filer).count,
                "examples/keymap.conf の行数が既定と違う — ./Scripts/dump-examples.sh を走らせてください")

        // 2 ストローク（sort）も落とさない
        for name in defaults.prefixNames(for: .filer) {
            let before = defaults.prefixListing(for: .filer, prefix: name)
            let after = parsed.prefixListing(for: .filer, prefix: name)
            #expect(after.count == before.count, "\(name) の 2 ストロークが欠けている")
        }
    }

    @Test("example の patterns.conf は組み込みのパターンそのもの")
    func patternsMatchBuiltIn() throws {
        let text = try Self.read("patterns.conf")
        for pattern in PatternStore.builtIn {
            #expect(text.contains("\(pattern.label) = \(pattern.mask.displayText)"),
                    "\(pattern.label) が examples/patterns.conf に無い — ./Scripts/dump-examples.sh を走らせてください")
        }
    }

    @Test("example の設定ファイルに個人のホームパスが残っていない")
    func noAbsoluteHomePaths() throws {
        // places.conf は `~` に畳んで書かれる。畳み損ねると他人の環境で意味を失う
        let places = try Self.read("places.conf")
        #expect(!places.contains(NSHomeDirectory()),
                "places.conf にホームの絶対パスが残っている")
    }
}
