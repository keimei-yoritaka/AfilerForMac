import Foundation
import Testing
@testable import AfxCore

@Suite("PaneModel")
struct PaneModelTests {

    /// テスト用の一時ディレクトリを作り、終了時に消す
    private func withSandbox(_ body: (URL) throws -> Void) throws {
        let root = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("AfxMacTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try body(root)
    }

    private func make(_ root: URL, dirs: [String] = [], files: [String] = []) throws {
        for d in dirs {
            try FileManager.default.createDirectory(at: root.appendingPathComponent(d), withIntermediateDirectories: true)
        }
        for f in files {
            try Data("x".utf8).write(to: root.appendingPathComponent(f))
        }
    }

    @Test("一覧には '..' が先頭に入る")
    func listingHasParent() throws {
        try withSandbox { root in
            try make(root, dirs: ["sub"], files: ["a.txt", "b.txt"])
            let model = PaneModel(url: root)
            #expect(model.entries.first?.isParent == true)
            #expect(model.entries.map(\.name) == ["..", "sub", "a.txt", "b.txt"])
        }
    }

    @Test("隠しファイルは既定で出さない")
    func hiddenFilesAreExcluded() throws {
        try withSandbox { root in
            try make(root, files: ["visible.txt", ".hidden"])
            let model = PaneModel(url: root)
            #expect(!model.entries.contains { $0.name == ".hidden" })
            model.showHidden = true
            model.reload()
            #expect(model.entries.contains { $0.name == ".hidden" })
        }
    }

    @Test("カーソルは常に範囲内に収まる")
    func cursorIsClamped() throws {
        try withSandbox { root in
            try make(root, files: ["a.txt"])
            let model = PaneModel(url: root)
            model.setCursor(9999)
            #expect(model.cursor == model.entries.count - 1)
            model.setCursor(-5)
            #expect(model.cursor == 0)
            model.moveCursor(by: -1)
            #expect(model.cursor == 0)
        }
    }

    @Test("↑↓ は端で反対側へ回り込む")
    func cursorWrapsAtEnds() throws {
        try withSandbox { root in
            try make(root, files: ["a.txt", "b.txt"])
            let model = PaneModel(url: root)
            // ["..", "a.txt", "b.txt"]
            #expect(model.entries.count == 3)

            model.moveCursorToBottom()
            model.moveCursorWrapping(by: 1)
            #expect(model.cursor == 0)

            model.moveCursorWrapping(by: -1)
            #expect(model.cursor == 2)
        }
    }

    @Test("ページ送りは端で止まる（回り込まない）")
    func pageMoveClampsAtEnds() throws {
        try withSandbox { root in
            try make(root, files: ["a.txt", "b.txt", "c.txt"])
            let model = PaneModel(url: root)
            model.moveCursor(by: 100)
            #expect(model.cursor == model.entries.count - 1)
            model.moveCursor(by: 100)
            #expect(model.cursor == model.entries.count - 1)
            model.moveCursor(by: -100)
            #expect(model.cursor == 0)
        }
    }

    @Test("空の一覧で回り込ませても落ちない")
    func wrappingOnEmptyListing() throws {
        try withSandbox { root in
            let locked = root.appendingPathComponent("locked")
            try FileManager.default.createDirectory(at: locked, withIntermediateDirectories: true)
            let model = PaneModel(url: locked)
            model.reload()
            model.moveCursorWrapping(by: 1)
            #expect(model.cursor == 0)
        }
    }

    @Test("親に戻ると、出てきたディレクトリにカーソルが合う")
    func cursorFollowsBackToParent() throws {
        try withSandbox { root in
            try make(root, dirs: ["alpha", "beta", "gamma"])
            let model = PaneModel(url: root.appendingPathComponent("beta"))
            #expect(model.goToParent())
            #expect(model.cursorEntry?.name == "beta")
        }
    }

    @Test("履歴を戻る・進む")
    func history() throws {
        try withSandbox { root in
            try make(root, dirs: ["sub"])
            let sub = root.appendingPathComponent("sub")
            let model = PaneModel(url: root)

            #expect(!model.canGoBack)
            model.navigate(to: sub)
            #expect(model.url.path == sub.standardizedFileURL.path)
            #expect(model.canGoBack)

            #expect(model.goBack())
            #expect(model.url.path == root.standardizedFileURL.path)
            #expect(model.canGoForward)

            #expect(model.goForward())
            #expect(model.url.path == sub.standardizedFileURL.path)
        }
    }

    @Test("ソート順を変えてもカーソルは同じファイルに残る")
    func cursorSurvivesResort() throws {
        try withSandbox { root in
            try make(root, files: ["a.txt", "b.txt", "c.txt"])
            let model = PaneModel(url: root)
            model.setCursor(model.entries.firstIndex { $0.name == "b.txt" }!)
            model.sortOrder = SortOrder(key: .nameNumeric, ascending: false)
            #expect(model.cursorEntry?.name == "b.txt")
        }
    }

    @Test("再読み込みしても消えたファイルのマークは残さない")
    func marksAreReconciledOnReload() throws {
        try withSandbox { root in
            try make(root, files: ["a.txt", "b.txt"])
            let model = PaneModel(url: root)
            model.toggleMark(at: model.entries.firstIndex { $0.name == "a.txt" }!)
            model.toggleMark(at: model.entries.firstIndex { $0.name == "b.txt" }!)
            #expect(model.marks.count == 2)

            try FileManager.default.removeItem(at: root.appendingPathComponent("b.txt"))
            model.reload()
            #expect(model.marks == ["a.txt"])
        }
    }

    @Test("'..' はマークできない")
    func parentCannotBeMarked() throws {
        try withSandbox { root in
            try make(root, files: ["a.txt"])
            let model = PaneModel(url: root)
            model.toggleMark(at: 0)
            #expect(model.marks.isEmpty)
        }
    }

    @Test("マークが無ければ操作対象はカーソル位置の 1 件")
    func targetsFallBackToCursor() throws {
        try withSandbox { root in
            try make(root, files: ["a.txt", "b.txt"])
            let model = PaneModel(url: root)
            model.setCursor(model.entries.firstIndex { $0.name == "a.txt" }!)
            #expect(model.targets.map(\.name) == ["a.txt"])

            model.toggleMark(at: model.entries.firstIndex { $0.name == "b.txt" }!)
            #expect(model.targets.map(\.name) == ["b.txt"])
        }
    }

    @Test("読めないディレクトリでも '..' で脱出できる")
    func unreadableDirectoryStillEscapable() throws {
        try withSandbox { root in
            let locked = root.appendingPathComponent("locked")
            try FileManager.default.createDirectory(at: locked, withIntermediateDirectories: true)
            try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: locked.path)
            defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: locked.path) }

            let model = PaneModel(url: locked)
            #expect(model.loadError != nil)
            #expect(model.entries.map(\.name) == [".."])
            #expect(model.goToParent())
        }
    }
}

@Suite("書庫の中の表示")
struct PaneArchiveTests {

    private func withSandbox(_ body: (URL) throws -> Void) throws {
        let root = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("AfxPaneArchive-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try body(root)
    }

    private func entry(_ name: String, in archive: URL, dir: Bool = false) -> FileEntry {
        FileEntry(
            isParent: false, url: archive.appendingPathComponent(name), name: name,
            isDirectory: dir, isSymlink: false, isHidden: false, isPackage: false,
            size: 1, allocatedSize: 1, modificationDate: Date())
    }

    @Test("書庫に入ると '..' 付きの一覧になり、パス表示が変わる")
    func entering() throws {
        try withSandbox { root in
            let archive = root.appendingPathComponent("x.zip")
            try Data("dummy".utf8).write(to: archive)
            let model = PaneModel(url: root)

            let context = ArchiveContext(archiveURL: archive)
            model.showArchive(context, entries: [entry("a.txt", in: archive),
                                                 entry("sub", in: archive, dir: true)])

            #expect(model.isInArchive)
            #expect(model.entries.first?.isParent == true, "書庫のルートでも .. は出す")
            #expect(model.entries.map(\.name).contains("a.txt"))
            #expect(model.displayPath == archive.path)
            #expect(model.summary.hasPrefix("[書庫]"))
        }
    }

    @Test("階層を降りるとパス表示に内部パスが付く")
    func nested() throws {
        try withSandbox { root in
            let archive = root.appendingPathComponent("x.zip")
            try Data("dummy".utf8).write(to: archive)
            let model = PaneModel(url: root)

            let deep = ArchiveContext(archiveURL: archive, internalPath: "src/sub")
            model.showArchive(deep, entries: [entry("src/sub/b.txt", in: archive)])
            #expect(model.displayPath == archive.path + "/src/sub")
            #expect(deep.parent?.internalPath == "src")
            #expect(ArchiveContext(archiveURL: archive, internalPath: "src").parent?.isAtRoot == true)
            #expect(ArchiveContext(archiveURL: archive).parent == nil, "ルートの上は書庫の外")
        }
    }

    @Test("書庫を抜けると元のディレクトリに戻り、書庫にカーソルが合う")
    func leaving() throws {
        try withSandbox { root in
            let archive = root.appendingPathComponent("x.zip")
            try Data("dummy".utf8).write(to: archive)
            try Data("other".utf8).write(to: root.appendingPathComponent("a.txt"))
            let model = PaneModel(url: root)

            model.showArchive(ArchiveContext(archiveURL: archive),
                              entries: [entry("inner.txt", in: archive)])
            model.leaveArchive()

            #expect(!model.isInArchive)
            #expect(model.displayPath == root.path)
            #expect(model.cursorEntry?.name == "x.zip", "抜けた先で書庫にカーソルが合っていない")
        }
    }

    @Test("書庫の中では reload がファイルシステムを読みに行かない")
    func reloadDoesNotEscape() throws {
        try withSandbox { root in
            let archive = root.appendingPathComponent("x.zip")
            try Data("dummy".utf8).write(to: archive)
            let model = PaneModel(url: root)
            model.showArchive(ArchiveContext(archiveURL: archive),
                              entries: [entry("inner.txt", in: archive)])

            model.reload()
            #expect(model.isInArchive)
            #expect(model.entries.map(\.name).contains("inner.txt"))
        }
    }

    @Test("書庫の中で goToParent を呼んでも外へ飛び出さない")
    func goToParentDoesNotEscapeArchive() throws {
        try withSandbox { root in
            let inner = root.appendingPathComponent("dir")
            try FileManager.default.createDirectory(at: inner, withIntermediateDirectories: true)
            let archive = inner.appendingPathComponent("x.zip")
            try Data("dummy".utf8).write(to: archive)

            let model = PaneModel(url: inner)
            model.showArchive(ArchiveContext(archiveURL: archive, internalPath: "src"),
                              entries: [entry("src/a.txt", in: archive)])

            // 書庫の中では何もしない。実パスを辿って親へ行ってしまわないこと。
            #expect(model.goToParent() == false)
            #expect(model.isInArchive)
            #expect(model.displayPath == archive.path + "/src")
        }
    }

    @Test("書庫を抜けた先は書庫が置かれていたディレクトリ（その親ではない）")
    func leavingLandsInTheArchivesDirectory() throws {
        try withSandbox { root in
            let inner = root.appendingPathComponent("dir")
            try FileManager.default.createDirectory(at: inner, withIntermediateDirectories: true)
            let archive = inner.appendingPathComponent("x.zip")
            try Data("dummy".utf8).write(to: archive)

            let model = PaneModel(url: inner)
            model.showArchive(ArchiveContext(archiveURL: archive), entries: [])
            model.leaveArchive()

            #expect(model.url.path == inner.standardizedFileURL.path)
            #expect(model.cursorEntry?.name == "x.zip")
        }
    }

    @Test("普通のディレクトリへ移動すると書庫から抜ける")
    func navigatingLeavesArchive() throws {
        try withSandbox { root in
            let archive = root.appendingPathComponent("x.zip")
            try Data("dummy".utf8).write(to: archive)
            try FileManager.default.createDirectory(
                at: root.appendingPathComponent("dir"), withIntermediateDirectories: true)
            let model = PaneModel(url: root)

            model.showArchive(ArchiveContext(archiveURL: archive), entries: [])
            model.navigate(to: root.appendingPathComponent("dir"))
            #expect(!model.isInArchive)
        }
    }
}
