import Foundation
import Testing
@testable import AfxFileOps

@Suite("衝突の解決")
struct ConflictTests {

    private func setUp() throws -> (Sandbox, URL, URL) {
        let box = try Sandbox()
        let src = try box.dir("src")
        let dst = try box.dir("dst")
        try box.file("src/a.txt", contents: "NEW")
        try box.file("dst/a.txt", contents: "OLD")
        return (box, src, dst)
    }

    @Test("スキップすると宛先は元のまま")
    func skip() async throws {
        let (box, src, dst) = try setUp(); defer { box.cleanUp() }
        let summary = await FileOperationRunner.run(
            FileOpRequest(kind: .copy, sources: [src.appendingPathComponent("a.txt")],
                          destinationDirectory: dst),
            ui: StubUI(.skip))
        #expect(summary.skipped == 1)
        #expect(summary.succeeded == 0)
        #expect(box.read("dst/a.txt") == "OLD")
    }

    @Test("上書きすると宛先が入れ替わる")
    func overwrite() async throws {
        let (box, src, dst) = try setUp(); defer { box.cleanUp() }
        let summary = await FileOperationRunner.run(
            FileOpRequest(kind: .copy, sources: [src.appendingPathComponent("a.txt")],
                          destinationDirectory: dst),
            ui: StubUI(.overwrite))
        #expect(summary.succeeded == 1)
        #expect(box.read("dst/a.txt") == "NEW")
    }

    @Test("別名で残すと両方そろう")
    func keepBoth() async throws {
        let (box, src, dst) = try setUp(); defer { box.cleanUp() }
        let summary = await FileOperationRunner.run(
            FileOpRequest(kind: .copy, sources: [src.appendingPathComponent("a.txt")],
                          destinationDirectory: dst),
            ui: StubUI(.keepBoth))
        #expect(summary.succeeded == 1)
        #expect(box.read("dst/a.txt") == "OLD")
        #expect(box.read("dst/a 2.txt") == "NEW")
    }

    @Test("中止すると残りは処理しない")
    func cancel() async throws {
        let box = try Sandbox(); defer { box.cleanUp() }
        let src = try box.dir("src")
        let dst = try box.dir("dst")
        try box.file("src/a.txt", contents: "NEW")
        try box.file("src/b.txt", contents: "NEW")
        try box.file("dst/a.txt", contents: "OLD")

        let summary = await FileOperationRunner.run(
            FileOpRequest(kind: .copy,
                          sources: [src.appendingPathComponent("a.txt"),
                                    src.appendingPathComponent("b.txt")],
                          destinationDirectory: dst),
            ui: StubUI(.cancel))
        #expect(summary.cancelled)
        #expect(summary.succeeded == 0)
        #expect(!box.exists("dst/b.txt"))
    }

    @Test("「すべてに適用」なら二度と尋ねない")
    func applyToAllAsksOnce() async throws {
        let box = try Sandbox(); defer { box.cleanUp() }
        let src = try box.dir("src")
        let dst = try box.dir("dst")
        for name in ["a", "b", "c"] {
            try box.file("src/\(name).txt", contents: "NEW")
            try box.file("dst/\(name).txt", contents: "OLD")
        }

        let ui = StubUI(.overwrite, applyToAll: true)
        let summary = await FileOperationRunner.run(
            FileOpRequest(kind: .copy,
                          sources: ["a", "b", "c"].map { src.appendingPathComponent("\($0).txt") },
                          destinationDirectory: dst),
            ui: ui)

        #expect(ui.conflictCount == 1, "1 回だけ尋ねるはず")
        #expect(summary.succeeded == 3)
        #expect(box.read("dst/c.txt") == "NEW")
    }

    @Test("ディレクトリを上書きすると中身がマージされる")
    func directoryMerge() async throws {
        let box = try Sandbox(); defer { box.cleanUp() }
        let dst = try box.dir("dst")
        try box.file("src/tree/new.txt", contents: "NEW")
        try box.file("dst/tree/kept.txt", contents: "KEPT")

        let summary = await FileOperationRunner.run(
            FileOpRequest(kind: .copy,
                          sources: [box.root.appendingPathComponent("src/tree")],
                          destinationDirectory: dst),
            ui: StubUI(.overwrite))

        #expect(summary.failures.isEmpty)
        #expect(box.read("dst/tree/new.txt") == "NEW")
        #expect(box.read("dst/tree/kept.txt") == "KEPT", "既にあったファイルが消えている")
    }
}

@Suite("危険な操作を実行前に弾く")
struct ValidationTests {

    @Test("同じ場所へのコピーは弾く")
    func sameLocation() throws {
        let box = try Sandbox(); defer { box.cleanUp() }
        let file = try box.file("src/a.txt")
        let rejection = FileOperationRunner.validate(
            source: file, destinationDirectory: box.root.appendingPathComponent("src"))
        #expect(rejection == .sameLocation)
    }

    @Test("自分自身の中へは入れられない")
    func intoItself() throws {
        let box = try Sandbox(); defer { box.cleanUp() }
        let tree = try box.dir("tree")
        let inside = try box.dir("tree/inside")
        #expect(FileOperationRunner.validate(source: tree, destinationDirectory: inside) == .intoItself)
        #expect(FileOperationRunner.validate(source: tree, destinationDirectory: tree) == .intoItself)
    }

    @Test("存在しない元は弾く")
    func missingSource() throws {
        let box = try Sandbox(); defer { box.cleanUp() }
        let missing = box.root.appendingPathComponent("nope.txt")
        #expect(FileOperationRunner.validate(source: missing, destinationDirectory: box.root) == .sourceMissing)
    }

    @Test("弾かれた対象は失敗として報告され、他は処理される")
    func rejectionIsReported() async throws {
        let box = try Sandbox(); defer { box.cleanUp() }
        let dst = try box.dir("dst")
        let good = try box.file("src/good.txt", contents: "OK")
        let missing = box.root.appendingPathComponent("src/nope.txt")

        let summary = await FileOperationRunner.run(
            FileOpRequest(kind: .copy, sources: [missing, good], destinationDirectory: dst),
            ui: StubUI())

        #expect(summary.failures.count == 1)
        #expect(summary.succeeded == 1)
        #expect(box.read("dst/good.txt") == "OK")
    }
}
