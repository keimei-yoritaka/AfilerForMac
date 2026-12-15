import Foundation
import Testing
@testable import AfxArchive

@Suite("bsdtar の一覧を読む")
struct ArchiveListingTests {

    @Test("普通の行を読む")
    func basicLine() {
        let item = ArchiveListing.parseLine(
            "-rw-r--r--  0 501    0           6 Aug 26 14:21 src/a.txt", now: Date())
        #expect(item?.path == "src/a.txt")
        #expect(item?.isDirectory == false)
        #expect(item?.size == 6)
    }

    @Test("ディレクトリは末尾の / を落として扱う")
    func directoryLine() {
        let item = ArchiveListing.parseLine(
            "drwxr-xr-x  0 501    0           0 Aug 26 14:21 src/sub/", now: Date())
        #expect(item?.path == "src/sub")
        #expect(item?.isDirectory == true)
    }

    @Test("名前に空白が入っても切れない")
    func nameWithSpaces() {
        let item = ArchiveListing.parseLine(
            "-rw-r--r--  0 501    0           1 Aug 26 14:21 src/sub/b c.txt", now: Date())
        #expect(item?.path == "src/sub/b c.txt")
    }

    @Test("日本語のファイル名")
    func japaneseName() {
        let item = ArchiveListing.parseLine(
            "-rw-r--r--  0 501    0           1 Aug 26 14:21 src/日本語 の 資料.txt", now: Date())
        #expect(item?.path == "src/日本語 の 資料.txt")
    }

    @Test("シンボリックリンクは矢印以降を落とす")
    func symlink() {
        let item = ArchiveListing.parseLine(
            "lrwxr-xr-x  0 501    0           0 Aug 26 14:21 src/link -> a.txt", now: Date())
        #expect(item?.path == "src/link")
    }

    @Test("年が入る形式と時刻の形式の両方を読む")
    func dateFormats() {
        let now = Date()
        let old = ArchiveListing.parseLine(
            "-rw-r--r--  0 501    0           0 Jan  2  2020 old.txt", now: now)
        let date = try! #require(old?.modificationDate)
        #expect(Calendar.current.component(.year, from: date) == 2020)
        #expect(Calendar.current.component(.month, from: date) == 1)
        #expect(Calendar.current.component(.day, from: date) == 2)

        let recent = ArchiveListing.parseLine(
            "-rw-r--r--  0 501    0           0 Aug 26 14:21 new.txt", now: now)
        #expect(recent?.modificationDate != nil)
    }

    @Test("未来になる日付は前の年とみなす")
    func futureDateFallsBackAYear() {
        // 1 月 1 日から見た 12 月 31 日は去年のはず
        var components = DateComponents()
        components.year = 2026; components.month = 1; components.day = 1
        let now = Calendar.current.date(from: components)!

        let item = ArchiveListing.parseLine(
            "-rw-r--r--  0 501    0           0 Dec 31 23:00 x.txt", now: now)
        let date = try! #require(item?.modificationDate)
        #expect(Calendar.current.component(.year, from: date) == 2025)
    }

    @Test("読めない行は捨てる")
    func garbageLines() {
        #expect(ArchiveListing.parseLine("", now: Date()) == nil)
        #expect(ArchiveListing.parseLine("短い行", now: Date()) == nil)
        #expect(ArchiveListing.parse("ゴミ\n\nもっとゴミ").isEmpty)
    }
}

@Suite("書庫の中の階層")
struct ArchiveHierarchyTests {

    private let items = [
        ArchiveItem(path: "src", isDirectory: true, size: 0, modificationDate: nil),
        ArchiveItem(path: "src/a.txt", isDirectory: false, size: 6, modificationDate: nil),
        ArchiveItem(path: "src/sub/b c.txt", isDirectory: false, size: 1, modificationDate: nil),
        ArchiveItem(path: "src/sub/deep/leaf.txt", isDirectory: false, size: 2, modificationDate: nil),
        ArchiveItem(path: "top.txt", isDirectory: false, size: 3, modificationDate: nil),
    ]

    @Test("ルート直下")
    func rootChildren() {
        let children = ArchiveListing.children(of: "", in: items)
        #expect(children.map(\.path).sorted() == ["src", "top.txt"])
        #expect(children.first { $0.path == "src" }?.isDirectory == true)
    }

    @Test("一段下")
    func nestedChildren() {
        let children = ArchiveListing.children(of: "src", in: items)
        #expect(children.map(\.path).sorted() == ["src/a.txt", "src/sub"])
    }

    @Test("項目として入っていない中間ディレクトリを補う")
    func synthesizesMissingDirectories() {
        // "src/sub" 自体は items に無いが、子から補われる
        #expect(items.contains { $0.path == "src/sub" } == false)
        let children = ArchiveListing.children(of: "src", in: items)
        let sub = try! #require(children.first { $0.path == "src/sub" })
        #expect(sub.isDirectory)

        let deeper = ArchiveListing.children(of: "src/sub", in: items)
        #expect(deeper.map(\.path).sorted() == ["src/sub/b c.txt", "src/sub/deep"])
    }

    @Test("補ったディレクトリより本物の項目を優先する")
    func realEntryWins() {
        let withReal = items + [
            ArchiveItem(path: "src/sub", isDirectory: true, size: 0,
                        modificationDate: Date(timeIntervalSince1970: 1000))
        ]
        let children = ArchiveListing.children(of: "src", in: withReal)
        let sub = try! #require(children.first { $0.path == "src/sub" })
        #expect(sub.modificationDate != nil, "本物の項目が補いに負けている")
    }
}

@Suite("書庫の判定")
struct ArchiveFormatTests {

    @Test("拡張子で書庫かどうかを見る")
    func detection() {
        #expect(ArchiveFormat.isArchive(URL(fileURLWithPath: "/tmp/a.zip")))
        #expect(ArchiveFormat.isArchive(URL(fileURLWithPath: "/tmp/a.tar.gz")))
        #expect(ArchiveFormat.isArchive(URL(fileURLWithPath: "/tmp/a.7z")))
        #expect(ArchiveFormat.isArchive(URL(fileURLWithPath: "/tmp/A.ZIP")))
        #expect(!ArchiveFormat.isArchive(URL(fileURLWithPath: "/tmp/a.txt")))
        #expect(!ArchiveFormat.isArchive(URL(fileURLWithPath: "/tmp/noext")))
    }

    @Test("展開先のディレクトリ名は二段の拡張子も落とす")
    func baseName() {
        #expect(ArchiveFormat.baseName(of: URL(fileURLWithPath: "/tmp/a.zip")) == "a")
        #expect(ArchiveFormat.baseName(of: URL(fileURLWithPath: "/tmp/a.tar.gz")) == "a")
        #expect(ArchiveFormat.baseName(of: URL(fileURLWithPath: "/tmp/報告書.tar.bz2")) == "報告書")
    }

    @Test("外部ツールが要る形式は導入されているときだけ出す")
    func availability() {
        let formats = ArchiveTool.availableFormats()
        #expect(formats.contains(.zip))
        #expect(formats.contains(.tarGz))
        if ArchiveTool.locate("7zz") == nil {
            #expect(!formats.contains(.sevenZip))
        }
    }
}
