import Foundation
import Testing
@testable import AfxCore

/// 一時ディレクトリを 1 つ作って片付ける
private struct Box {
    let root: URL

    init() throws {
        root = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("AfxMacSize-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    func cleanUp() { try? FileManager.default.removeItem(at: root) }

    @discardableResult
    func file(_ path: String, bytes: Int) throws -> URL {
        let url = root.appendingPathComponent(path)
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(repeating: 0x41, count: bytes).write(to: url)
        return url
    }

    @discardableResult
    func dir(_ path: String) throws -> URL {
        let url = root.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
}

@Suite("サイズを測る")
struct DirectorySizerTests {

    @Test("ファイル 1 つの論理サイズは中身の長さ")
    func singleFile() throws {
        let box = try Box(); defer { box.cleanUp() }
        let a = try box.file("a.bin", bytes: 1234)

        let totals = DirectorySizer.measure([a])
        #expect(totals.logical == 1234)
        #expect(totals.files == 1)
        #expect(totals.directories == 0)
        #expect(!totals.cancelled)
    }

    @Test("ディレクトリは中まで数える")
    func directoryTree() throws {
        let box = try Box(); defer { box.cleanUp() }
        try box.file("tree/a.bin", bytes: 100)
        try box.file("tree/deep/b.bin", bytes: 200)
        try box.file("tree/deep/c.bin", bytes: 300)
        let tree = try box.dir("tree")

        let totals = DirectorySizer.measure([tree])
        #expect(totals.logical == 600)
        #expect(totals.files == 3)
        // tree 自身 + tree/deep
        #expect(totals.directories == 2)
    }

    @Test("起点のディレクトリを二重に数えない")
    func rootCountedOnce() throws {
        let box = try Box(); defer { box.cleanUp() }
        let empty = try box.dir("empty")

        let totals = DirectorySizer.measure([empty])
        #expect(totals.directories == 1)
        #expect(totals.files == 0)
        #expect(totals.logical == 0)
    }

    @Test("複数を渡すと合算する")
    func multipleTargets() throws {
        let box = try Box(); defer { box.cleanUp() }
        let a = try box.file("a.bin", bytes: 10)
        try box.file("tree/b.bin", bytes: 20)
        let tree = try box.dir("tree")

        let totals = DirectorySizer.measure([a, tree])
        #expect(totals.logical == 30)
        #expect(totals.files == 2)
        #expect(totals.directories == 1)
    }

    @Test("隠しファイルも数える")
    func hiddenFilesCount() throws {
        let box = try Box(); defer { box.cleanUp() }
        try box.file("tree/.hidden", bytes: 42)
        let tree = try box.dir("tree")

        let totals = DirectorySizer.measure([tree])
        #expect(totals.files == 1)
        #expect(totals.logical == 42)
    }

    @Test("打ち切れる")
    func cancellation() throws {
        let box = try Box(); defer { box.cleanUp() }
        for i in 0..<20 { try box.file("tree/\(i).bin", bytes: 10) }
        let tree = try box.dir("tree")

        let totals = DirectorySizer.measure([tree]) { true }
        #expect(totals.cancelled)
        #expect(totals.files < 20)
    }

    @Test("実在しないものは黙って 0 として扱う")
    func missingIsIgnored() throws {
        let box = try Box(); defer { box.cleanUp() }
        let ghost = box.root.appendingPathComponent("nowhere.bin")

        let totals = DirectorySizer.measure([ghost])
        #expect(totals.logical == 0)
        #expect(totals.files == 0)
    }
}

@Suite("パスの文字列")
struct PathFormatTests {

    private let urls = [
        URL(fileURLWithPath: "/tmp/work/report.tar.gz"),
        URL(fileURLWithPath: "/tmp/work/note.txt"),
        URL(fileURLWithPath: "/tmp/other/photo.jpg"),
    ]

    @Test("フルパスは改行で並べる")
    func fullPaths() {
        let text = PathFormat.text(for: urls, style: .full)
        #expect(text == """
            /tmp/work/report.tar.gz
            /tmp/work/note.txt
            /tmp/other/photo.jpg
            """)
    }

    @Test("ディレクトリのみは重複を畳む")
    func directoriesDeduped() {
        let text = PathFormat.text(
            for: urls, style: .directory, removingDuplicates: true)
        // 並び順は保ったまま、同じディレクトリは 1 行に
        #expect(text == "/tmp/work\n/tmp/other")
    }

    @Test("名前と、拡張子を除いた名前")
    func namesAndStems() {
        #expect(PathFormat.pieces(for: urls, style: .name)
            == ["report.tar.gz", "note.txt", "photo.jpg"])
        // 拡張子は 1 つだけ落とす（.tar.gz は .tar が残る）
        #expect(PathFormat.pieces(for: urls, style: .stem)
            == ["report.tar", "note", "photo"])
    }

    @Test("file:// の形にもできる")
    func fileURLs() {
        let text = PathFormat.text(
            for: [URL(fileURLWithPath: "/tmp/a b.txt")], style: .fileURL)
        #expect(text == "file:///tmp/a%20b.txt")
    }

    @Test("引用符を付けると空白入りの名前が壊れない")
    func quoting() {
        let text = PathFormat.text(
            for: [URL(fileURLWithPath: "/tmp/a b.txt")], style: .full, quoted: true)
        #expect(text == "'/tmp/a b.txt'")
        // シングルクォートを含む名前もそのまま渡せる形になる
        let tricky = PathFormat.text(
            for: [URL(fileURLWithPath: "/tmp/it's.txt")], style: .full, quoted: true)
        #expect(tricky == "'/tmp/it'\\''s.txt'")
    }

    @Test("区切りを選べる")
    func separators() {
        let two = Array(urls.prefix(2))
        #expect(PathFormat.text(for: two, style: .name, separator: .space)
            == "report.tar.gz note.txt")
        #expect(PathFormat.text(for: two, style: .name, separator: .comma)
            == "report.tar.gz, note.txt")
    }

    @Test("ディレクトリの URL でも末尾に / を残さない")
    func directoryURLHasNoTrailingSlash() {
        // URL(fileURLWithPath:) は実在するディレクトリだと末尾に / を足す
        let tmp = URL(fileURLWithPath: "/tmp", isDirectory: true)
        #expect(PathFormat.pieces(for: [tmp], style: .full) == ["/tmp"])
    }
}
