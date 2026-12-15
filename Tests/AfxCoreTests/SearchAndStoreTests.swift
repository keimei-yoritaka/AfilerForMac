import Foundation
import Testing
@testable import AfxCore

@Suite("配下の検索")
struct FileSearcherTests {

    private func makeTree() throws -> URL {
        let root = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("AfxSearch-\(UUID().uuidString)")
        let fm = FileManager.default
        try fm.createDirectory(at: root.appendingPathComponent("deep/deeper"), withIntermediateDirectories: true)
        try Data("hello world\nsecond line\n".utf8).write(to: root.appendingPathComponent("top.txt"))
        try Data("nothing here\n".utf8).write(to: root.appendingPathComponent("deep/other.txt"))
        try Data("hello again\n".utf8).write(to: root.appendingPathComponent("deep/deeper/leaf.md"))
        try Data("x".utf8).write(to: root.appendingPathComponent(".hidden.txt"))
        return root
    }

    @Test("ワイルドカード無しの語は部分一致で探す")
    func partialNameMatch() async throws {
        let root = try makeTree(); defer { try? FileManager.default.removeItem(at: root) }
        let hits = await FileSearcher.findByName(root: root, pattern: "lea", showHidden: false)
        #expect(hits.map(\.relativePath) == ["deep/deeper/leaf.md"])
    }

    @Test("ワイルドカードを含む語はそのまま照合する")
    func globNameMatch() async throws {
        let root = try makeTree(); defer { try? FileManager.default.removeItem(at: root) }
        let hits = await FileSearcher.findByName(root: root, pattern: "*.txt", showHidden: false)
        #expect(Set(hits.map(\.relativePath)) == ["top.txt", "deep/other.txt"])
    }

    @Test("隠しファイルは既定で探さない")
    func skipsHiddenByDefault() async throws {
        let root = try makeTree(); defer { try? FileManager.default.removeItem(at: root) }
        let without = await FileSearcher.findByName(root: root, pattern: "hidden", showHidden: false)
        #expect(without.isEmpty)
        let with = await FileSearcher.findByName(root: root, pattern: "hidden", showHidden: true)
        #expect(with.count == 1)
    }

    @Test("内容検索は行番号と行の中身を返す")
    func grepReturnsLines() async throws {
        let root = try makeTree(); defer { try? FileManager.default.removeItem(at: root) }
        let hits = await FileSearcher.grep(
            root: root, query: "hello", mask: .all, ignoreCase: false, showHidden: false)

        #expect(hits.count == 2)
        let top = try #require(hits.first { $0.relativePath == "top.txt" })
        #expect(top.lineNumber == 1)
        #expect(top.lineText == "hello world")
    }

    @Test("内容検索はマスクで対象を絞れる")
    func grepRespectsMask() async throws {
        let root = try makeTree(); defer { try? FileManager.default.removeItem(at: root) }
        let hits = await FileSearcher.grep(
            root: root, query: "hello", mask: FileMask.parse("*.md"),
            ignoreCase: false, showHidden: false)
        #expect(hits.map(\.relativePath) == ["deep/deeper/leaf.md"])
    }

    @Test("大文字小文字を無視できる")
    func grepIgnoreCase() async throws {
        let root = try makeTree(); defer { try? FileManager.default.removeItem(at: root) }
        let sensitive = await FileSearcher.grep(
            root: root, query: "HELLO", mask: .all, ignoreCase: false, showHidden: false)
        #expect(sensitive.isEmpty)
        let insensitive = await FileSearcher.grep(
            root: root, query: "HELLO", mask: .all, ignoreCase: true, showHidden: false)
        #expect(insensitive.count == 2)
    }

    @Test("バイナリファイルは読み飛ばす")
    func skipsBinary() async throws {
        let root = try makeTree(); defer { try? FileManager.default.removeItem(at: root) }
        var bytes = Data("hello".utf8)
        bytes.append(0)
        bytes.append(contentsOf: [0xFF, 0xFE, 0x00])
        try bytes.write(to: root.appendingPathComponent("blob.bin"))

        let hits = await FileSearcher.grep(
            root: root, query: "hello", mask: .all, ignoreCase: false, showHidden: false)
        #expect(!hits.contains { $0.relativePath == "blob.bin" })
    }

    @Test("Shift_JIS のテキストも読める")
    func readsShiftJIS() async throws {
        let root = try makeTree(); defer { try? FileManager.default.removeItem(at: root) }
        let sjis = try #require("日本語のテキスト".data(using: .shiftJIS))
        try sjis.write(to: root.appendingPathComponent("sjis.txt"))

        let hits = await FileSearcher.grep(
            root: root, query: "日本語", mask: .all, ignoreCase: false, showHidden: false)
        #expect(hits.contains { $0.relativePath == "sjis.txt" })
    }
}

@Suite("登録場所とパターンの保存")
struct StoreTests {

    private func tempFile() -> URL {
        URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("AfxStore-\(UUID().uuidString)/places.conf")
    }

    @Test("ラベル = パス の行を読む")
    func parsing() {
        let places = PlaceStore.parse("""
            # コメント
            home = ~
            tmp  = /tmp

            壊れた行
            """)
        #expect(places.map(\.label) == ["home", "tmp"])
        #expect(places[0].url.path == NSHomeDirectory())
        #expect(places[1].url.path == "/tmp")
    }

    @Test("先頭 1 文字がメニューの選択キーになる")
    func keyIsFirstCharacter() {
        #expect(Place(label: "Desktop", url: URL(fileURLWithPath: "/")).key == "d")
        #expect(Place(label: "", url: URL(fileURLWithPath: "/")).key == nil)
    }

    @Test("トグルで追加と削除が入れ替わる")
    func toggleAddsAndRemoves() throws {
        let file = tempFile()
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        let store = PlaceStore(fileURL: file)
        let url = URL(fileURLWithPath: "/tmp")

        #expect(!store.contains(url))
        #expect(store.toggle(url, label: "tmp") == true)
        #expect(store.contains(url))
        #expect(store.toggle(url, label: "tmp") == false)
        #expect(!store.contains(url))
    }

    @Test("保存した内容を読み直せる")
    func roundTrip() throws {
        let file = tempFile()
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }

        let store = PlaceStore(fileURL: file)
        store.toggle(URL(fileURLWithPath: "/tmp"), label: "tmp")
        store.toggle(FileManager.default.homeDirectoryForCurrentUser, label: "home")

        let reloaded = PlaceStore(fileURL: file)
        #expect(reloaded.places.map(\.label) == ["tmp", "home"])
        // ホーム配下は ~ に短縮して保存される
        let text = try String(contentsOf: file, encoding: .utf8)
        #expect(text.contains("home = ~"))
    }

    @Test("既定のパターンは頭文字が重ならない")
    func builtInPatternKeysAreUnique() {
        let keys = PatternStore.builtIn.compactMap(\.key)
        #expect(keys.count == PatternStore.builtIn.count)
        #expect(Set(keys).count == keys.count, "頭文字が重なると 1 打で選べない")
    }

    @Test("パターンファイルを読み書きできる")
    func patternRoundTrip() throws {
        let file = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("AfxPattern-\(UUID().uuidString)/patterns.conf")
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }

        let store = PatternStore(fileURL: file)   // 無ければ既定を書き出す
        #expect(!store.patterns.isEmpty)

        let reloaded = PatternStore(fileURL: file)
        #expect(reloaded.patterns.map(\.label) == store.patterns.map(\.label))
        let image = try #require(reloaded.patterns.first { $0.label == "image" })
        #expect(image.mask.matches("photo.HEIC"))
    }
}
