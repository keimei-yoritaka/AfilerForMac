import Foundation
import Testing
@testable import AfxCore

@Suite("ソート")
struct SortTests {

    private func entry(_ name: String, dir: Bool = false, size: Int64 = 0, minutes: Int = 0) -> FileEntry {
        FileEntry(
            isParent: false,
            url: URL(fileURLWithPath: "/tmp/\(name)"),
            name: name,
            isDirectory: dir, isSymlink: false, isHidden: name.hasPrefix("."), isPackage: false,
            size: size, allocatedSize: size,
            modificationDate: Date(timeIntervalSince1970: TimeInterval(minutes * 60))
        )
    }

    @Test("nameNumeric は数値順、name は単純比較")
    func numericVsPlainName() {
        let names = ["10.txt", "2.txt", "1.txt", "11.txt"]
        let entries = names.map { entry($0) }

        let numeric = EntrySorter.sort(entries, by: SortOrder(key: .nameNumeric)).map(\.name)
        #expect(numeric == ["1.txt", "2.txt", "10.txt", "11.txt"])

        let plain = EntrySorter.sort(entries, by: SortOrder(key: .name)).map(\.name)
        #expect(plain == ["1.txt", "10.txt", "11.txt", "2.txt"])
    }

    @Test("ディレクトリを先頭に固める")
    func directoriesFirst() {
        let entries = [entry("b.txt"), entry("a-dir", dir: true), entry("a.txt"), entry("z-dir", dir: true)]
        let sorted = EntrySorter.sort(entries, by: SortOrder(key: .nameNumeric)).map(\.name)
        #expect(sorted == ["a-dir", "z-dir", "a.txt", "b.txt"])
    }

    @Test("ディレクトリ優先は降順でも保たれる")
    func directoriesFirstWhenDescending() {
        let entries = [entry("b.txt"), entry("a-dir", dir: true), entry("a.txt")]
        let sorted = EntrySorter.sort(entries, by: SortOrder(key: .nameNumeric, ascending: false)).map(\.name)
        #expect(sorted.first == "a-dir")
        #expect(sorted == ["a-dir", "b.txt", "a.txt"])
    }

    @Test("'..' は常に先頭でソート対象外")
    func parentStaysOnTop() {
        let entries = [entry("a.txt"), FileEntry.parent(of: URL(fileURLWithPath: "/tmp/sub")), entry("b.txt")]
        for key in SortKey.allCases {
            for ascending in [true, false] {
                let sorted = EntrySorter.sort(entries, by: SortOrder(key: key, ascending: ascending))
                #expect(sorted.first?.isParent == true, "\(key) \(ascending) で '..' が先頭でない")
            }
        }
    }

    @Test("サイズ・日時・拡張子")
    func otherKeys() {
        let entries = [
            entry("c.md", size: 300, minutes: 1),
            entry("a.txt", size: 100, minutes: 3),
            entry("b.zip", size: 200, minutes: 2),
        ]
        #expect(EntrySorter.sort(entries, by: SortOrder(key: .size)).map(\.name) == ["a.txt", "b.zip", "c.md"])
        #expect(EntrySorter.sort(entries, by: SortOrder(key: .time)).map(\.name) == ["c.md", "b.zip", "a.txt"])
        #expect(EntrySorter.sort(entries, by: SortOrder(key: .ext)).map(\.name) == ["c.md", "a.txt", "b.zip"])
    }

    @Test("同値のときは名前で安定する")
    func stableOnTies() {
        let entries = [entry("c.txt", size: 10), entry("a.txt", size: 10), entry("b.txt", size: 10)]
        #expect(EntrySorter.sort(entries, by: SortOrder(key: .size)).map(\.name) == ["a.txt", "b.txt", "c.txt"])
        #expect(EntrySorter.sort(entries, by: SortOrder(key: .size, ascending: false)).map(\.name) == ["a.txt", "b.txt", "c.txt"])
    }
}
