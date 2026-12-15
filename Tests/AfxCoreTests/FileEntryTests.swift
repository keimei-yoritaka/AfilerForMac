import Foundation
import Testing
@testable import AfxCore

@Suite("FileEntry と正規化")
struct FileEntryTests {

    @Test("列挙した名前は NFC に正規化される")
    func namesAreNormalizedToNFC() throws {
        let root = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("AfxMacNFC-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        // "が" を NFD（か + 濁点）で作る
        let decomposed = "\u{304B}\u{3099}.txt"
        try Data("x".utf8).write(to: root.appendingPathComponent(decomposed))

        let entries = try DirectoryLister.list(at: root, showHidden: false)
        #expect(entries.count == 1)
        let name = try #require(entries.first?.name)
        #expect(name == "が.txt")
        #expect(name == name.precomposedStringWithCanonicalMapping)
        // NFD のまま比較すると一致しないことの確認（正規化が効いている証拠）
        #expect(name.unicodeScalars.count == 5)
    }

    @Test("拡張子と stem")
    func extAndStem() {
        let file = FileEntry(
            isParent: false, url: URL(fileURLWithPath: "/tmp/Report.TXT"), name: "Report.TXT",
            isDirectory: false, isSymlink: false, isHidden: false, isPackage: false,
            size: 0, allocatedSize: 0, modificationDate: .distantPast
        )
        #expect(file.ext == "txt")
        #expect(file.stem == "Report")
    }

    @Test("ディレクトリは拡張子を持たないが、パッケージはファイル扱い")
    func packageBehavesAsFile() {
        func entry(dir: Bool, package: Bool) -> FileEntry {
            FileEntry(
                isParent: false, url: URL(fileURLWithPath: "/tmp/Thing.app"), name: "Thing.app",
                isDirectory: dir, isSymlink: false, isHidden: false, isPackage: package,
                size: 0, allocatedSize: 0, modificationDate: .distantPast
            )
        }
        #expect(entry(dir: true, package: false).ext == "")
        #expect(entry(dir: true, package: false).behavesAsDirectory)
        #expect(entry(dir: true, package: true).ext == "app")
        #expect(!entry(dir: true, package: true).behavesAsDirectory)
    }

    @Test("サイズ表記")
    func byteFormatting() {
        #expect(ByteFormat.short(0) == "0")
        #expect(ByteFormat.short(999) == "999")
        #expect(ByteFormat.short(1024) == "1.0K")
        #expect(ByteFormat.short(1024 * 20) == "20K")
        #expect(ByteFormat.short(1024 * 1024 * 3) == "3.0M")
    }
}
