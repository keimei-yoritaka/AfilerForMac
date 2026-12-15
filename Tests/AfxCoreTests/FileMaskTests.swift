import Foundation
import Testing
@testable import AfxCore

@Suite("ファイルマスク")
struct FileMaskTests {

    @Test("区切りは ; でも空白でも , でもよい")
    func parsing() {
        #expect(FileMask.parse("*.jpg;*.png").patterns == ["*.jpg", "*.png"])
        #expect(FileMask.parse("*.jpg *.png").patterns == ["*.jpg", "*.png"])
        #expect(FileMask.parse("*.jpg, *.png").patterns == ["*.jpg", "*.png"])
    }

    @Test("* と *.* はすべてに一致する")
    func matchesEverything() {
        #expect(FileMask.all.matchesEverything)
        #expect(FileMask.parse("*.*").matchesEverything)
        #expect(FileMask.parse("").matchesEverything)
        #expect(!FileMask.parse("*.pdf").matchesEverything)
        // 素通しなら拡張子の無い名前にも当たる
        #expect(FileMask.all.matches("README"))
    }

    @Test("大文字・小文字を区別しない")
    func caseInsensitive() {
        let mask = FileMask.parse("*.jpg")
        #expect(mask.matches("photo.jpg"))
        #expect(mask.matches("PHOTO.JPG"))
        #expect(mask.matches("Photo.Jpg"))
        #expect(!mask.matches("photo.jpeg"))
    }

    @Test("? と [] はシェルと同じ意味になる")
    func globSyntax() {
        #expect(FileMask.parse("a?.txt").matches("ab.txt"))
        #expect(!FileMask.parse("a?.txt").matches("abc.txt"))
        #expect(FileMask.parse("[abc]*.txt").matches("banana.txt"))
        #expect(!FileMask.parse("[abc]*.txt").matches("zebra.txt"))
    }

    @Test("複数パターンはどれかに当たればよい")
    func multiplePatterns() {
        let mask = FileMask.parse("*.jpg;*.png")
        #expect(mask.matches("a.jpg"))
        #expect(mask.matches("a.png"))
        #expect(!mask.matches("a.gif"))
    }

    @Test("NFD の名前でも一致する")
    func normalizesBeforeMatching() {
        // "が" を NFD（か + 濁点）で書いたファイル名
        let decomposed = "\u{304B}\u{3099}ぞう.png"
        #expect(FileMask.parse("*.png").matches(decomposed))
        #expect(FileMask.parse("が*").matches(decomposed))
    }
}

@Suite("マスクとマークの適用")
struct PaneMaskTests {

    private func withSandbox(_ body: (URL) throws -> Void) throws {
        let root = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("AfxMask-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try body(root)
    }

    private func populate(_ root: URL) throws {
        for name in ["a.txt", "b.pdf", "c.pdf", "d.jpg"] {
            try Data("x".utf8).write(to: root.appendingPathComponent(name))
        }
        try FileManager.default.createDirectory(
            at: root.appendingPathComponent("sub"), withIntermediateDirectories: true)
    }

    @Test("マスクはファイルだけを絞り込み、ディレクトリは残す")
    func maskKeepsDirectories() throws {
        try withSandbox { root in
            try populate(root)
            let model = PaneModel(url: root)
            model.mask = FileMask.parse("*.pdf")

            let names = model.entries.map(\.name)
            #expect(names.contains("b.pdf"))
            #expect(names.contains("c.pdf"))
            #expect(!names.contains("a.txt"))
            // ディレクトリを消すと移動できなくなるので必ず残す
            #expect(names.contains("sub"))
            #expect(names.contains(".."))
        }
    }

    @Test("マスクを戻すと全部見える")
    func maskCanBeCleared() throws {
        try withSandbox { root in
            try populate(root)
            let model = PaneModel(url: root)
            model.mask = FileMask.parse("*.pdf")
            #expect(model.entries.count < 6)
            model.mask = .all
            #expect(model.entries.map(\.name).contains("a.txt"))
        }
    }

    @Test("ワイルドカードマークは一致したファイルだけを付ける")
    func wildcardMark() throws {
        try withSandbox { root in
            try populate(root)
            let model = PaneModel(url: root)
            let added = model.markMatching(FileMask.parse("*.pdf"))

            #expect(added == 2)
            #expect(model.marks == ["b.pdf", "c.pdf"])
            // 既にマーク済みのものは数えない
            #expect(model.markMatching(FileMask.parse("*.pdf")) == 0)
        }
    }

    @Test("隠しファイルの表示を切り替えると読み直す")
    func hiddenToggleReloads() throws {
        try withSandbox { root in
            try populate(root)
            try Data("x".utf8).write(to: root.appendingPathComponent(".secret"))
            let model = PaneModel(url: root)
            #expect(!model.entries.map(\.name).contains(".secret"))
            model.showHidden = true
            #expect(model.entries.map(\.name).contains(".secret"))
        }
    }

    @Test("findIndex は指定位置から折り返して一周する")
    func findIndexWraps() throws {
        try withSandbox { root in
            try populate(root)
            let model = PaneModel(url: root)
            let names = model.entries.map(\.name)
            let target = try #require(names.firstIndex(of: "a.txt"))

            // 自分より後ろから探し始めても、一周して見つかる
            let found = model.findIndex(matching: { $0.name == "a.txt" }, from: target + 1)
            #expect(found == target)
            #expect(model.findIndex(matching: { $0.name == "nope" }, from: 0) == nil)
        }
    }
}
