import Foundation
import Testing
@testable import AfxFileOps

@Suite("同じ場所へのコピーの名前")
struct CopyNameTests {

    @Test("拡張子の手前に _copy を足す")
    func insertsBeforeExtension() {
        #expect(CopyName.make(for: "report.txt") == "report_copy.txt")
        #expect(CopyName.make(for: "写真.jpeg") == "写真_copy.jpeg")
    }

    @Test("拡張子が無ければ末尾に足す")
    func noExtension() {
        #expect(CopyName.make(for: "README") == "README_copy")
        #expect(CopyName.make(for: "src") == "src_copy")
    }

    @Test("拡張子が 2 つあるときは最後の . の手前")
    func lastDotWins() {
        // 「拡張子の区切り文字である . の手前」の素直な解釈
        #expect(CopyName.make(for: "report.tar.gz") == "report.tar_copy.gz")
    }

    @Test("先頭の . は拡張子の区切りではない")
    func dotfilesKeepTheirName() {
        // ここを間違えると `_copy.gitconfig` という別物になる
        #expect(CopyName.make(for: ".gitconfig") == ".gitconfig_copy")
        #expect(CopyName.make(for: ".vimrc") == ".vimrc_copy")
        // 隠しファイルでも拡張子があればそちらを優先する
        #expect(CopyName.make(for: ".claude.json") == ".claude_copy.json")
    }

    @Test("空白や記号が入っていても壊さない")
    func awkwardNames() {
        #expect(CopyName.make(for: "a b c.txt") == "a b c_copy.txt")
        #expect(CopyName.make(for: "報告書 v1.2.docx") == "報告書 v1.2_copy.docx")
    }

    @Test("末尾が . のときは拡張子なし扱い")
    func trailingDot() {
        #expect(CopyName.make(for: "odd.") == "odd_copy.")
    }

    // MARK: - リネームの入力欄で最初に選ばれる範囲

    @Test("拡張子を除いた部分を返す")
    func stemExcludesExtension() {
        #expect(CopyName.stem(of: "report.txt") == "report")
        #expect(CopyName.stem(of: "写真.jpeg") == "写真")
    }

    @Test("拡張子が無ければ丸ごと")
    func stemOfPlainName() {
        #expect(CopyName.stem(of: "README") == "README")
        #expect(CopyName.stem(of: "src") == "src")
    }

    @Test("拡張子が 2 つあるときは最後の . まで（Finder と同じ）")
    func stemOfDoubleExtension() {
        #expect(CopyName.stem(of: "report.tar.gz") == "report.tar")
    }

    @Test("隠しファイルの先頭の . は選択から外さない")
    func stemOfDotfiles() {
        // `.gitconfig` で `` だけが選ばれると、打ち始めた瞬間に名前が消える
        #expect(CopyName.stem(of: ".gitconfig") == ".gitconfig")
        #expect(CopyName.stem(of: ".vimrc") == ".vimrc")
        #expect(CopyName.stem(of: ".claude.json") == ".claude")
    }

    @Test("選ばれる長さが名前を超えない")
    func stemNeverExceedsTheName() {
        for name in ["a", ".", "..", "a.", ".a", "a.b.c", "", "日本語.txt"] {
            #expect(CopyName.stem(of: name).count <= name.count, "\(name) で長すぎる")
        }
    }

    @Test("実在しない名前を返す")
    func avoidsExistingNames() throws {
        let box = try Sandbox(); defer { box.cleanUp() }
        let src = try box.dir("src")
        let a = try box.file("src/a.txt")

        let first = CopyName.destination(for: a, in: src)
        #expect(first.lastPathComponent == "a_copy.txt")

        // 1 つ目ができている状態でもう一度
        try box.file("src/a_copy.txt")
        let second = CopyName.destination(for: a, in: src)
        #expect(second.lastPathComponent == "a_copy 2.txt")
        #expect(!FileManager.default.fileExists(atPath: second.path))
    }
}
