import Darwin
import Foundation
import Testing
@testable import AfxFileOps

@Suite("コピーと移動")
struct CopyMoveTests {

    @Test("ファイルを逆窓へコピーする")
    func copyFiles() async throws {
        let box = try Sandbox(); defer { box.cleanUp() }
        let src = try box.dir("src")
        let dst = try box.dir("dst")
        try box.file("src/a.txt", contents: "AAA")
        try box.file("src/b.txt", contents: "BBB")

        let summary = await FileOperationRunner.run(
            FileOpRequest(kind: .copy,
                          sources: [src.appendingPathComponent("a.txt"),
                                    src.appendingPathComponent("b.txt")],
                          destinationDirectory: dst),
            ui: StubUI())

        #expect(summary.succeeded == 2)
        #expect(summary.failures.isEmpty)
        #expect(box.read("dst/a.txt") == "AAA")
        #expect(box.read("dst/b.txt") == "BBB")
        // コピーなので元は残る
        #expect(box.exists("src/a.txt"))
    }

    @Test("ディレクトリを丸ごとコピーする")
    func copyDirectoryTree() async throws {
        let box = try Sandbox(); defer { box.cleanUp() }
        let dst = try box.dir("dst")
        try box.file("src/tree/deep/leaf.txt", contents: "LEAF")
        try box.file("src/tree/top.txt", contents: "TOP")

        let summary = await FileOperationRunner.run(
            FileOpRequest(kind: .copy,
                          sources: [box.root.appendingPathComponent("src/tree")],
                          destinationDirectory: dst),
            ui: StubUI())

        #expect(summary.failures.isEmpty)
        #expect(summary.succeeded == 2)   // ファイル 2 つ。ディレクトリは数えない
        #expect(box.read("dst/tree/deep/leaf.txt") == "LEAF")
        #expect(box.read("dst/tree/top.txt") == "TOP")
    }

    @Test("移動すると元が消える")
    func moveRemovesSource() async throws {
        let box = try Sandbox(); defer { box.cleanUp() }
        let dst = try box.dir("dst")
        try box.file("src/a.txt", contents: "AAA")

        let summary = await FileOperationRunner.run(
            FileOpRequest(kind: .move,
                          sources: [box.root.appendingPathComponent("src/a.txt")],
                          destinationDirectory: dst),
            ui: StubUI())

        #expect(summary.succeeded == 1)
        #expect(box.read("dst/a.txt") == "AAA")
        #expect(!box.exists("src/a.txt"))
    }

    @Test("拡張属性が保たれる")
    func extendedAttributesSurvive() async throws {
        let box = try Sandbox(); defer { box.cleanUp() }
        let dst = try box.dir("dst")
        let source = try box.file("src/a.txt", contents: "AAA")

        let name = "com.afxmac.test"
        let value = "keep-me"
        _ = value.withCString { bytes in
            name.withCString { key in
                setxattr(source.path, key, bytes, strlen(bytes), 0, 0)
            }
        }

        _ = await FileOperationRunner.run(
            FileOpRequest(kind: .copy, sources: [source], destinationDirectory: dst),
            ui: StubUI())

        let copied = dst.appendingPathComponent("a.txt")
        var buffer = [CChar](repeating: 0, count: 64)
        let length = name.withCString { key in
            getxattr(copied.path, key, &buffer, 64, 0, 0)
        }
        #expect(length == value.utf8.count, "拡張属性が失われている")
        #expect(String(cString: buffer) == value)
    }

    @Test("シンボリックリンクは辿らずリンクのまま複製する")
    func symlinksAreNotFollowed() async throws {
        let box = try Sandbox(); defer { box.cleanUp() }
        let dst = try box.dir("dst")
        let target = try box.file("src/real.txt", contents: "REAL")
        let link = box.root.appendingPathComponent("src/link.txt")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: target)

        _ = await FileOperationRunner.run(
            FileOpRequest(kind: .copy, sources: [link], destinationDirectory: dst),
            ui: StubUI())

        let copied = dst.appendingPathComponent("link.txt")
        let values = try copied.resourceValues(forKeys: [.isSymbolicLinkKey])
        #expect(values.isSymbolicLink == true)
    }
}

@Suite("同じ場所へのコピー（複製）")
struct DuplicateInPlaceTests {

    @Test("同じフォルダへコピーすると _copy が付いて複製される")
    func duplicatesWithSuffix() async throws {
        let box = try Sandbox(); defer { box.cleanUp() }
        let src = try box.dir("src")
        let a = try box.file("src/a.txt", contents: "AAA")

        let summary = await FileOperationRunner.run(
            FileOpRequest(kind: .copy, sources: [a], destinationDirectory: src),
            ui: StubUI())

        #expect(summary.succeeded == 1)
        #expect(summary.failures.isEmpty)
        #expect(box.read("src/a_copy.txt") == "AAA")
        // 元はそのまま
        #expect(box.read("src/a.txt") == "AAA")
    }

    @Test("繰り返すと 2 つ目が増える")
    func repeatedDuplication() async throws {
        let box = try Sandbox(); defer { box.cleanUp() }
        let src = try box.dir("src")
        let a = try box.file("src/a.txt", contents: "AAA")

        for _ in 0..<2 {
            _ = await FileOperationRunner.run(
                FileOpRequest(kind: .copy, sources: [a], destinationDirectory: src),
                ui: StubUI())
        }
        #expect(box.exists("src/a_copy.txt"))
        #expect(box.exists("src/a_copy 2.txt"))
    }

    @Test("複製では衝突を尋ねない")
    func neverAsksWhenDuplicating() async throws {
        let box = try Sandbox(); defer { box.cleanUp() }
        let src = try box.dir("src")
        let a = try box.file("src/a.txt", contents: "AAA")
        try box.file("src/a_copy.txt", contents: "先客")

        let ui = StubUI(.cancel)   // 尋ねられたら中止＝失敗するはず
        let summary = await FileOperationRunner.run(
            FileOpRequest(kind: .copy, sources: [a], destinationDirectory: src), ui: ui)

        #expect(ui.conflictCount == 0, "同じ場所へのコピーで衝突を尋ねてはいけない")
        #expect(summary.succeeded == 1)
        #expect(box.read("src/a_copy.txt") == "先客", "先にあったものを壊さない")
        #expect(box.read("src/a_copy 2.txt") == "AAA")
    }

    @Test("フォルダも中身ごと複製できる")
    func duplicatesDirectories() async throws {
        let box = try Sandbox(); defer { box.cleanUp() }
        try box.file("src/tree/deep/leaf.txt", contents: "LEAF")
        let src = try box.dir("src")
        let tree = src.appendingPathComponent("tree")

        let summary = await FileOperationRunner.run(
            FileOpRequest(kind: .copy, sources: [tree], destinationDirectory: src),
            ui: StubUI())

        #expect(summary.failures.isEmpty)
        #expect(box.read("src/tree_copy/deep/leaf.txt") == "LEAF")
        #expect(box.read("src/tree/deep/leaf.txt") == "LEAF")
    }

    @Test("複数まとめて複製できる")
    func duplicatesSeveral() async throws {
        let box = try Sandbox(); defer { box.cleanUp() }
        let src = try box.dir("src")
        let a = try box.file("src/a.txt", contents: "A")
        let b = try box.file("src/b.md", contents: "B")

        let summary = await FileOperationRunner.run(
            FileOpRequest(kind: .copy, sources: [a, b], destinationDirectory: src),
            ui: StubUI())

        #expect(summary.succeeded == 2)
        #expect(box.read("src/a_copy.txt") == "A")
        #expect(box.read("src/b_copy.md") == "B")
    }

    @Test("同じ場所への移動は今までどおり断る")
    func moveInPlaceStillRejected() async throws {
        let box = try Sandbox(); defer { box.cleanUp() }
        let src = try box.dir("src")
        let a = try box.file("src/a.txt", contents: "AAA")

        let summary = await FileOperationRunner.run(
            FileOpRequest(kind: .move, sources: [a], destinationDirectory: src),
            ui: StubUI())

        #expect(summary.succeeded == 0)
        #expect(summary.failures.count == 1)
        #expect(box.read("src/a.txt") == "AAA", "元が消えてはいけない")
        #expect(!box.exists("src/a_copy.txt"))
    }

    @Test("別の場所へのコピーは名前を変えない")
    func normalCopyKeepsTheName() async throws {
        let box = try Sandbox(); defer { box.cleanUp() }
        let dst = try box.dir("dst")
        let a = try box.file("src/a.txt", contents: "AAA")

        _ = await FileOperationRunner.run(
            FileOpRequest(kind: .copy, sources: [a], destinationDirectory: dst),
            ui: StubUI())

        #expect(box.read("dst/a.txt") == "AAA")
        #expect(!box.exists("dst/a_copy.txt"))
    }
}

@Suite("名前を変えてコピー（リネームしてコピー）")
struct RenamedCopyTests {

    @Test("フォルダは中身ごと運び、名前が変わるのは先頭だけ")
    func copiesTreeRenamingOnlyTheTop() async throws {
        let box = try Sandbox(); defer { box.cleanUp() }
        try box.file("src/tree/top.txt", contents: "TOP")
        try box.file("src/tree/sub/deep/leaf.txt", contents: "LEAF")
        try box.dir("src/tree/empty")
        let src = box.root.appendingPathComponent("src")
        let tree = src.appendingPathComponent("tree")

        let summary = await FileOperationRunner.run(
            FileOpRequest(kind: .copy, sources: [tree], destinationDirectory: src,
                          rootName: "renamed"),
            ui: StubUI(.cancel))

        #expect(summary.failures.isEmpty)
        #expect(summary.succeeded == 2)
        #expect(box.names(in: "src") == ["renamed", "tree"], "_copy は付けない")
        #expect(box.names(in: "src/renamed") == ["empty", "sub", "top.txt"])
        #expect(box.read("src/renamed/top.txt") == "TOP")
        #expect(box.read("src/renamed/sub/deep/leaf.txt") == "LEAF")
        // 元はそのまま
        #expect(box.read("src/tree/sub/deep/leaf.txt") == "LEAF")
    }

    @Test("ファイルも指定した名前でコピーする")
    func copiesFileWithGivenName() async throws {
        let box = try Sandbox(); defer { box.cleanUp() }
        let src = try box.dir("src")
        let a = try box.file("src/a.txt", contents: "AAA")

        let summary = await FileOperationRunner.run(
            FileOpRequest(kind: .copy, sources: [a], destinationDirectory: src, rootName: "b.md"),
            ui: StubUI())

        #expect(summary.succeeded == 1)
        #expect(box.names(in: "src") == ["a.txt", "b.md"])
        #expect(box.read("src/b.md") == "AAA")
    }

    @Test("指定した名前が既にあれば衝突として尋ねる")
    func asksWhenGivenNameExists() async throws {
        let box = try Sandbox(); defer { box.cleanUp() }
        let src = try box.dir("src")
        let a = try box.file("src/a.txt", contents: "AAA")
        try box.file("src/b.txt", contents: "先客")

        let ui = StubUI(.skip)
        let summary = await FileOperationRunner.run(
            FileOpRequest(kind: .copy, sources: [a], destinationDirectory: src, rootName: "b.txt"),
            ui: ui)

        #expect(ui.conflictCount == 1)
        #expect(summary.skipped == 1)
        #expect(box.read("src/b.txt") == "先客")
    }

    @Test("運ぶものが複数なら名前の指定は効かない")
    func ignoredForMultipleSources() throws {
        let box = try Sandbox(); defer { box.cleanUp() }
        let request = FileOpRequest(
            kind: .copy,
            sources: [box.root.appendingPathComponent("a"), box.root.appendingPathComponent("b")],
            destinationDirectory: box.root, rootName: "x")
        #expect(request.rootName == nil)
    }
}
