import Foundation
import Testing
@testable import AfxFileOps

/// ボリュームをまたぐ移動（コピーしてから元を消す経路）の検証。
/// 実際に 2 つのボリュームを用意する代わりに `forceDeepCopy` でその経路を通す。
@Suite("ボリュームをまたぐ移動")
struct DeepMoveTests {

    @Test("運び終えてから元を消す")
    func deepMoveRemovesSourceAfterCopy() async throws {
        let box = try Sandbox(); defer { box.cleanUp() }
        let dst = try box.dir("dst")
        try box.file("src/tree/deep/leaf.txt", contents: "LEAF")
        try box.file("src/tree/top.txt", contents: "TOP")

        let summary = await FileOperationRunner.run(
            FileOpRequest(kind: .move,
                          sources: [box.root.appendingPathComponent("src/tree")],
                          destinationDirectory: dst),
            ui: StubUI(), forceDeepCopy: true)

        #expect(summary.failures.isEmpty)
        #expect(box.read("dst/tree/deep/leaf.txt") == "LEAF")
        #expect(box.read("dst/tree/top.txt") == "TOP")
        #expect(!box.exists("src/tree"), "運び終えた元が残っている")
    }

    @Test("スキップした木の元は消さない")
    func skippedTreeKeepsSource() async throws {
        let box = try Sandbox(); defer { box.cleanUp() }
        try box.file("src/tree/a.txt", contents: "NEW")
        try box.file("dst/tree/a.txt", contents: "OLD")

        let summary = await FileOperationRunner.run(
            FileOpRequest(kind: .move,
                          sources: [box.root.appendingPathComponent("src/tree")],
                          destinationDirectory: box.root.appendingPathComponent("dst")),
            ui: StubUI(.skip), forceDeepCopy: true)

        #expect(summary.skipped == 1)
        #expect(box.exists("src/tree/a.txt"), "スキップしたのに元が消えている")
        #expect(box.read("dst/tree/a.txt") == "OLD")
    }

    @Test("中止したら元は消さない")
    func cancelledMoveKeepsSource() async throws {
        let box = try Sandbox(); defer { box.cleanUp() }
        try box.file("src/tree/a.txt", contents: "NEW")
        try box.file("dst/tree/a.txt", contents: "OLD")

        let summary = await FileOperationRunner.run(
            FileOpRequest(kind: .move,
                          sources: [box.root.appendingPathComponent("src/tree")],
                          destinationDirectory: box.root.appendingPathComponent("dst")),
            ui: StubUI(.cancel), forceDeepCopy: true)

        #expect(summary.cancelled)
        #expect(box.exists("src/tree/a.txt"))
    }

    @Test("Task を畳むと途中で止まり、元は消えない")
    func cancellationStopsTheRun() async throws {
        let box = try Sandbox(); defer { box.cleanUp() }
        let dst = try box.dir("dst")
        for index in 0..<200 {
            try box.file("src/tree/f\(index).txt", contents: "\(index)")
        }

        let task = Task {
            await FileOperationRunner.run(
                FileOpRequest(kind: .move,
                              sources: [box.root.appendingPathComponent("src/tree")],
                              destinationDirectory: dst),
                ui: StubUI(), forceDeepCopy: true)
        }
        task.cancel()
        let summary = await task.value

        #expect(summary.cancelled)
        #expect(box.exists("src/tree"), "中止したのに元が消えている")
    }
}
