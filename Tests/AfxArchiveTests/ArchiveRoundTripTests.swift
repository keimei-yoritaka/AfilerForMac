import Foundation
import Testing
@testable import AfxArchive

/// 実際に固めて、一覧して、展開するところまでを通しで確かめる。
/// 標準コマンドに委ねている部分なので、パーサ単体のテストだけでは足りない。
@Suite("圧縮と展開の往復")
struct ArchiveRoundTripTests {

    private struct Box {
        let root: URL
        let source: URL
        func cleanUp() { try? FileManager.default.removeItem(at: root) }
    }

    /// 日本語・空白・入れ子を含む素材を作る
    private func makeBox() throws -> Box {
        let root = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("AfxArchive-\(UUID().uuidString)")
        let source = root.appendingPathComponent("src")
        let fm = FileManager.default
        try fm.createDirectory(at: source.appendingPathComponent("sub"), withIntermediateDirectories: true)
        try Data("hello".utf8).write(to: source.appendingPathComponent("a.txt"))
        try Data("x".utf8).write(to: source.appendingPathComponent("sub/b c.txt"))
        try Data("y".utf8).write(to: source.appendingPathComponent("日本語 資料.txt"))
        return Box(root: root, source: source)
    }

    @Test("形式ごとに固めて一覧できる", arguments: [ArchiveFormat.zip, .tar, .tarGz, .tarBz2])
    func createAndList(format: ArchiveFormat) async throws {
        let box = try makeBox(); defer { box.cleanUp() }
        let archive = box.root.appendingPathComponent("out.\(format.fileExtension)")

        try await ArchiveTool.create([box.source], format: format, at: archive)
        #expect(FileManager.default.fileExists(atPath: archive.path))

        let items = try await ArchiveTool.list(archive)
        let paths = Set(items.map(\.path))
        #expect(paths.contains("src/a.txt"), "\(format): \(paths)")
        #expect(paths.contains("src/sub/b c.txt"), "空白入りの名前が壊れている: \(paths)")
        #expect(paths.contains("src/日本語 資料.txt"), "日本語の名前が壊れている: \(paths)")
    }

    @Test("展開すると中身が戻る", arguments: [ArchiveFormat.zip, .tarGz])
    func extractAll(format: ArchiveFormat) async throws {
        let box = try makeBox(); defer { box.cleanUp() }
        let archive = box.root.appendingPathComponent("out.\(format.fileExtension)")
        let destination = box.root.appendingPathComponent("out")

        try await ArchiveTool.create([box.source], format: format, at: archive)
        try await ArchiveTool.extract(archive, to: destination)

        let restored = destination.appendingPathComponent("src/a.txt")
        #expect(try String(contentsOf: restored, encoding: .utf8) == "hello")
        let spaced = destination.appendingPathComponent("src/sub/b c.txt")
        #expect(FileManager.default.fileExists(atPath: spaced.path))
        let japanese = destination.appendingPathComponent("src/日本語 資料.txt")
        #expect(FileManager.default.fileExists(atPath: japanese.path))
    }

    @Test("指定した項目だけ取り出せる")
    func extractSelectedItems() async throws {
        let box = try makeBox(); defer { box.cleanUp() }
        let archive = box.root.appendingPathComponent("out.tar.gz")
        let destination = box.root.appendingPathComponent("picked")

        try await ArchiveTool.create([box.source], format: .tarGz, at: archive)
        try await ArchiveTool.extract(archive, items: ["src/a.txt"], to: destination)

        #expect(FileManager.default.fileExists(
            atPath: destination.appendingPathComponent("src/a.txt").path))
        #expect(!FileManager.default.fileExists(
            atPath: destination.appendingPathComponent("src/sub/b c.txt").path),
            "指定していないものまで出ている")
    }

    @Test("複数を 1 つの zip にまとめられる")
    func zipWithSeveralInputs() async throws {
        let box = try makeBox(); defer { box.cleanUp() }
        try Data("z".utf8).write(to: box.root.appendingPathComponent("top.txt"))
        let archive = box.root.appendingPathComponent("many.zip")

        try await ArchiveTool.create(
            [box.source, box.root.appendingPathComponent("top.txt")],
            format: .zip, at: archive)

        let paths = Set(try await ArchiveTool.list(archive).map(\.path))
        #expect(paths.contains { $0.hasSuffix("src/a.txt") }, "\(paths)")
        #expect(paths.contains { $0.hasSuffix("top.txt") }, "\(paths)")
    }

    @Test("書庫でないものを読もうとしても落ちない")
    func notAnArchive() async throws {
        let box = try makeBox(); defer { box.cleanUp() }
        let fake = box.root.appendingPathComponent("fake.zip")
        try Data("これは書庫ではありません".utf8).write(to: fake)

        await #expect(throws: ArchiveTool.Failure.self) {
            _ = try await ArchiveTool.list(fake)
        }
    }
}

/// 「書庫を開いたとき、何が直下に並ぶか」を固定する。
/// ここを間違えると、余計な階層が挟まったり内部パスを引きずったりする。
@Suite("書庫の中の構造")
struct ArchiveStructureTests {

    private struct Box {
        let root: URL
        func cleanUp() { try? FileManager.default.removeItem(at: root) }
    }

    /// `work/` の中に a.txt, b c.txt, dir/sub/deep.txt を置く
    private func makeBox() throws -> (Box, URL) {
        let root = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("AfxStructure-\(UUID().uuidString)")
        let work = root.appendingPathComponent("work")
        let fm = FileManager.default
        try fm.createDirectory(at: work.appendingPathComponent("dir/sub"), withIntermediateDirectories: true)
        try Data("a".utf8).write(to: work.appendingPathComponent("a.txt"))
        try Data("b".utf8).write(to: work.appendingPathComponent("b c.txt"))
        try Data("d".utf8).write(to: work.appendingPathComponent("dir/sub/deep.txt"))
        return (Box(root: root), work)
    }

    private func topLevel(of items: [ArchiveItem]) -> Set<String> {
        Set(items.map { $0.path.split(separator: "/").first.map(String.init) ?? $0.path })
    }

    @Test("複数を固めると、選んだものが書庫の直下に並ぶ", arguments: [ArchiveFormat.zip, .tarGz])
    func multipleItemsLandAtTheRoot(format: ArchiveFormat) async throws {
        let (box, work) = try makeBox(); defer { box.cleanUp() }
        let archive = box.root.appendingPathComponent("many.\(format.fileExtension)")

        try await ArchiveTool.create(
            [work.appendingPathComponent("a.txt"),
             work.appendingPathComponent("b c.txt"),
             work.appendingPathComponent("dir")],
            format: format, at: archive)

        let items = try await ArchiveTool.list(archive)
        #expect(topLevel(of: items) == ["a.txt", "b c.txt", "dir"],
                "カレントディレクトリ名が混ざっている: \(topLevel(of: items))")
        #expect(items.contains { $0.path == "dir/sub/deep.txt" }, "階層が失われている")
    }

    @Test("ファイル 1 つを固めても親ディレクトリ名は入らない", arguments: [ArchiveFormat.zip, .tarGz])
    func singleFileHasNoParent(format: ArchiveFormat) async throws {
        let (box, work) = try makeBox(); defer { box.cleanUp() }
        let archive = box.root.appendingPathComponent("one.\(format.fileExtension)")

        try await ArchiveTool.create(
            [work.appendingPathComponent("a.txt")], format: format, at: archive)

        let items = try await ArchiveTool.list(archive)
        #expect(items.map(\.path) == ["a.txt"], "余計な階層が入っている: \(items.map(\.path))")
    }

    @Test("ディレクトリ 1 つを固めるとそのディレクトリ名が残る", arguments: [ArchiveFormat.zip, .tarGz])
    func singleDirectoryKeepsItsName(format: ArchiveFormat) async throws {
        let (box, work) = try makeBox(); defer { box.cleanUp() }
        let archive = box.root.appendingPathComponent("dir.\(format.fileExtension)")

        try await ArchiveTool.create(
            [work.appendingPathComponent("dir")], format: format, at: archive)

        let items = try await ArchiveTool.list(archive)
        #expect(topLevel(of: items) == ["dir"], "\(topLevel(of: items))")
        #expect(items.contains { $0.path == "dir/sub/deep.txt" })
    }

    @Test("深い階層から取り出すと内部パスを引きずらない")
    func extractingFromDeepInsideIsFlattened() async throws {
        let (box, work) = try makeBox(); defer { box.cleanUp() }
        let archive = box.root.appendingPathComponent("deep.tar.gz")
        try await ArchiveTool.create([work], format: .tarGz, at: archive)

        // 書庫の中の work/dir/sub にいるつもりで deep.txt を取り出す
        let destination = box.root.appendingPathComponent("out")
        try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
        try await ArchiveTool.extract(
            archive, items: ["work/dir/sub/deep.txt"], to: destination, stripComponents: 3)

        #expect(FileManager.default.fileExists(
            atPath: destination.appendingPathComponent("deep.txt").path),
            "出力先の直下に出ていない: \((try? FileManager.default.contentsOfDirectory(atPath: destination.path)) ?? [])")
        #expect(!FileManager.default.fileExists(
            atPath: destination.appendingPathComponent("work").path),
            "内部パスを引きずっている")
    }

    @Test("ルートから取り出すときは何も落とさない")
    func extractingFromRootKeepsNames() async throws {
        let (box, work) = try makeBox(); defer { box.cleanUp() }
        let archive = box.root.appendingPathComponent("root.tar.gz")
        try await ArchiveTool.create(
            [work.appendingPathComponent("a.txt"), work.appendingPathComponent("dir")],
            format: .tarGz, at: archive)

        let destination = box.root.appendingPathComponent("out")
        try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
        try await ArchiveTool.extract(archive, items: ["a.txt"], to: destination, stripComponents: 0)

        #expect(FileManager.default.fileExists(
            atPath: destination.appendingPathComponent("a.txt").path))
    }

    @Test("固めて開いて取り出すと中身が変わらない")
    func contentSurvivesTheRoundTrip() async throws {
        let (box, work) = try makeBox(); defer { box.cleanUp() }
        let archive = box.root.appendingPathComponent("rt.zip")
        try await ArchiveTool.create(
            [work.appendingPathComponent("b c.txt")], format: .zip, at: archive)

        let destination = box.root.appendingPathComponent("out")
        try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
        try await ArchiveTool.extract(archive, to: destination)

        let restored = destination.appendingPathComponent("b c.txt")
        #expect(try String(contentsOf: restored, encoding: .utf8) == "b")
    }
}

@Suite("拡張子から形式を決める")
struct ArchiveFormatDetectionTests {

    @Test("二段の拡張子を先に見る")
    func twoPartExtensions() {
        #expect(ArchiveFormat.from(fileName: "a.tar.gz") == .tarGz)
        #expect(ArchiveFormat.from(fileName: "a.tar.bz2") == .tarBz2)
        #expect(ArchiveFormat.from(fileName: "a.tar.xz") == .tarXz)
        // .tar より先に .tar.gz と判定されること
        #expect(ArchiveFormat.from(fileName: "a.tar") == .tar)
    }

    @Test("短縮形も受ける")
    func shortForms() {
        #expect(ArchiveFormat.from(fileName: "a.tgz") == .tarGz)
        #expect(ArchiveFormat.from(fileName: "a.tbz2") == .tarBz2)
        #expect(ArchiveFormat.from(fileName: "a.txz") == .tarXz)
    }

    @Test("大文字小文字を問わない")
    func caseInsensitive() {
        #expect(ArchiveFormat.from(fileName: "REPORT.ZIP") == .zip)
        #expect(ArchiveFormat.from(fileName: "報告書.7Z") == .sevenZip)
    }

    @Test("分からないものは nil")
    func unknown() {
        #expect(ArchiveFormat.from(fileName: "a.txt") == nil)
        #expect(ArchiveFormat.from(fileName: "noext") == nil)
    }
}

@Suite("圧縮ダイアログの既定名")
struct SuggestedNameTests {

    @Test("一番上のファイルの拡張子を落とした名前を使う")
    func usesTopmostFile() {
        #expect(ArchiveFormat.suggestedName(topmost: "file-1.txt", isDirectory: false) == "file-1.zip")
        #expect(ArchiveFormat.suggestedName(topmost: "報告書 v2.xlsx", isDirectory: false) == "報告書 v2.zip")
    }

    @Test("フォルダは拡張子を落とさない")
    func directoriesKeepTheirName() {
        // ドットを含むフォルダ名を削ってしまわないこと
        #expect(ArchiveFormat.suggestedName(topmost: "my.folder", isDirectory: true) == "my.folder.zip")
        #expect(ArchiveFormat.suggestedName(topmost: "fol-1", isDirectory: true) == "fol-1.zip")
    }

    @Test("既定は zip、形式を渡せばその拡張子になる")
    func formatDecidesExtension() {
        #expect(ArchiveFormat.suggestedName(topmost: "a.txt", isDirectory: false) == "a.zip")
        #expect(ArchiveFormat.suggestedName(topmost: "a.txt", isDirectory: false, format: .tarGz)
                == "a.tar.gz")
    }

    @Test("先頭のドットは拡張子ではないので残す")
    func dotFilesKeepTheirName() {
        // ".gitignore" の "gitignore" は拡張子ではなく名前
        #expect(ArchiveFormat.suggestedName(topmost: ".gitignore", isDirectory: false)
                == ".gitignore.zip")
    }

    @Test("名前が取れなくても空にならない")
    func neverEmpty() {
        #expect(ArchiveFormat.suggestedName(topmost: "", isDirectory: false) == "archive.zip")
    }
}
