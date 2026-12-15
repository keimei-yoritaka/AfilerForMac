import Foundation
import Testing
@testable import AfxCore

@Suite("窓の状態の写し取りと復元")
struct PaneStateTests {

    private func withSandbox(_ body: (URL) throws -> Void) throws {
        let root = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("AfxState-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try body(root)
    }

    private func populate(_ root: URL) throws {
        for name in ["a.txt", "b.pdf", "c.pdf", ".hidden"] {
            try Data("x".utf8).write(to: root.appendingPathComponent(name))
        }
        try FileManager.default.createDirectory(
            at: root.appendingPathComponent("sub"), withIntermediateDirectories: true)
    }

    @Test("写し取って戻すと、見え方がそのまま再現される")
    func roundTrip() throws {
        try withSandbox { root in
            try populate(root)
            let model = PaneModel(url: root)
            model.sortOrder = SortOrder(key: .size, ascending: false)
            model.columns = 3
            model.fontSize = 16
            model.showHidden = true
            model.mask = FileMask.parse("*.pdf")
            model.setCursor(model.entries.firstIndex { $0.name == "c.pdf" } ?? 0)

            let state = model.captureState()

            // 別の状態に散らしてから戻す
            let other = PaneModel(url: root)
            other.sortOrder = SortOrder(key: .name, ascending: true)
            other.columns = 1
            #expect(other.apply(state))

            #expect(other.url.path == root.standardizedFileURL.path)
            #expect(other.sortOrder.key == .size)
            #expect(other.sortOrder.ascending == false)
            #expect(other.columns == 3)
            #expect(other.fontSize == 16)
            #expect(other.showHidden)
            #expect(other.mask.patterns == ["*.pdf"])
            #expect(other.cursorEntry?.name == "c.pdf", "カーソルが戻っていない")
        }
    }

    @Test("マスクは素通しなら空で記録される")
    func emptyMaskIsNotRecorded() throws {
        try withSandbox { root in
            try populate(root)
            let model = PaneModel(url: root)
            #expect(model.captureState().maskPatterns.isEmpty)

            model.mask = FileMask.parse("*.pdf")
            #expect(model.captureState().maskPatterns == ["*.pdf"])
        }
    }

    @Test("記録した場所が消えていたら、その場に留まって false を返す")
    func missingDirectoryIsReported() throws {
        try withSandbox { root in
            try populate(root)
            let model = PaneModel(url: root)
            var state = model.captureState()
            state.path = root.appendingPathComponent("nowhere").path

            #expect(model.apply(state) == false)
            #expect(model.url.path == root.standardizedFileURL.path,
                    "開けない場所へ飛んでしまっている")
        }
    }

    @Test("カーソルにいたファイルが消えていても落ちない")
    func missingCursorFallsBack() throws {
        try withSandbox { root in
            try populate(root)
            let model = PaneModel(url: root)
            model.setCursor(model.entries.firstIndex { $0.name == "a.txt" } ?? 0)
            let state = model.captureState()

            try FileManager.default.removeItem(at: root.appendingPathComponent("a.txt"))
            #expect(model.apply(state))
            #expect(model.cursor == 0)
        }
    }

    @Test("書庫の中で写し取ると、書庫のある実ディレクトリが記録される")
    func archiveCapturesRealDirectory() throws {
        try withSandbox { root in
            try populate(root)
            let archive = root.appendingPathComponent("x.zip")
            try Data("dummy".utf8).write(to: archive)
            let model = PaneModel(url: root)
            model.showArchive(ArchiveContext(archiveURL: archive, internalPath: "src"), entries: [])

            let state = model.captureState()
            #expect(state.path == root.path)
            #expect(state.cursorName == nil)

            // 戻すと書庫からは出ている
            #expect(model.apply(state))
            #expect(!model.isInArchive)
        }
    }

    @Test("JSON にして読み直しても変わらない")
    func codableRoundTrip() throws {
        let state = PaneState(
            path: "/tmp/日本語 の 場所", cursorName: "a b.txt", sortKey: "size",
            sortAscending: false, directoriesFirst: true, columns: 2, fontSize: 14,
            showHidden: true, maskPatterns: ["*.pdf", "*.txt"])
        let window = WindowState(left: state, right: state, activeSide: 1)

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601

        let data = try encoder.encode(window)
        let restored = try decoder.decode(WindowState.self, from: data)
        #expect(restored.left == state)
        #expect(restored.activeSide == 1)
    }
}

@Suite("プッシュとポップ")
struct PanePushPopTests {

    private func withSandbox(_ body: (URL) throws -> Void) throws {
        let root = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("AfxPush-\(UUID().uuidString)")
        try FileManager.default.createDirectory(
            at: root.appendingPathComponent("sub/deep"), withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try body(root)
    }

    @Test("積んだ場所に戻れる")
    func pushThenPop() throws {
        try withSandbox { root in
            let model = PaneModel(url: root)
            model.pushState()
            #expect(model.hasPushedState)

            model.navigate(to: root.appendingPathComponent("sub/deep"))
            #expect(model.url.lastPathComponent == "deep")

            #expect(model.popState())
            #expect(model.url.path == root.standardizedFileURL.path)
            #expect(!model.hasPushedState)
        }
    }

    @Test("何も積んでいなければ何も起きない")
    func popWithoutPush() throws {
        try withSandbox { root in
            let model = PaneModel(url: root)
            #expect(model.popState() == false)
            #expect(model.url.path == root.standardizedFileURL.path)
        }
    }

    @Test("何度も積めて、積んだ順に戻る")
    func stackOrder() throws {
        try withSandbox { root in
            let model = PaneModel(url: root)
            model.pushState()                                   // root
            model.navigate(to: root.appendingPathComponent("sub"))
            model.pushState()                                   // sub
            model.navigate(to: root.appendingPathComponent("sub/deep"))

            #expect(model.popState())
            #expect(model.url.lastPathComponent == "sub")
            #expect(model.popState())
            #expect(model.url.path == root.standardizedFileURL.path)
        }
    }
}
