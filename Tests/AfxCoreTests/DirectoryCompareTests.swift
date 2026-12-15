import Foundation
import Testing
@testable import AfxCore

@Suite("同名ファイルの比較")
struct DirectoryCompareTests {

    private func entry(_ name: String, size: Int64 = 10, at seconds: TimeInterval = 1000,
                       dir: Bool = false) -> FileEntry {
        FileEntry(
            isParent: false, url: URL(fileURLWithPath: "/tmp/\(name)"), name: name,
            isDirectory: dir, isSymlink: false, isHidden: false, isPackage: false,
            size: size, allocatedSize: size,
            modificationDate: Date(timeIntervalSince1970: seconds))
    }

    @Test("相手に無いものは onlyHere")
    func onlyHere() {
        let result = DirectoryCompare.compare([entry("a.txt")], with: [])
        #expect(result["a.txt"] == .onlyHere)
    }

    @Test("日時で新旧を分ける")
    func newerAndOlder() {
        let here = [entry("a.txt", at: 2000), entry("b.txt", at: 1000)]
        let there = [entry("a.txt", at: 1000), entry("b.txt", at: 2000)]
        let result = DirectoryCompare.compare(here, with: there)
        #expect(result["a.txt"] == .newer)
        #expect(result["b.txt"] == .older)
    }

    @Test("日時が同じでサイズが違えば sizeDiffers")
    func sameTimeDifferentSize() {
        let result = DirectoryCompare.compare(
            [entry("a.txt", size: 10)], with: [entry("a.txt", size: 20)])
        #expect(result["a.txt"] == .sizeDiffers)
    }

    @Test("同じものは same")
    func identical() {
        let result = DirectoryCompare.compare([entry("a.txt")], with: [entry("a.txt")])
        #expect(result["a.txt"] == .same)
    }

    @Test("ディレクトリは中身まで見ない")
    func directoriesAreNotCompared() {
        let result = DirectoryCompare.compare(
            [entry("sub", at: 2000, dir: true)], with: [entry("sub", at: 1000, dir: true)])
        #expect(result["sub"] == .same)
    }

    @Test("'..' は対象外")
    func parentIsIgnored() {
        let parent = FileEntry.parent(of: URL(fileURLWithPath: "/tmp/x"))
        let result = DirectoryCompare.compare([parent, entry("a.txt")], with: [entry("a.txt")])
        #expect(result[".."] == nil)
        #expect(result.count == 1)
    }

    @Test("マークすべきなのは「相手に無い」か「新しい」か「サイズ違い」")
    func needsAttention() {
        #expect(DirectoryCompare.Difference.onlyHere.needsAttention)
        #expect(DirectoryCompare.Difference.newer.needsAttention)
        #expect(DirectoryCompare.Difference.sizeDiffers.needsAttention)
        #expect(!DirectoryCompare.Difference.older.needsAttention)
        #expect(!DirectoryCompare.Difference.same.needsAttention)
    }
}
