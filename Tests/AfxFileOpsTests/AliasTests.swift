import Foundation
import Testing
@testable import AfxFileOps

@Suite("エイリアスの作成")
struct AliasTests {

    @Test("ファイルのエイリアスを作ると元を指す")
    func aliasPointsBack() throws {
        let box = try Sandbox(); defer { box.cleanUp() }
        let dst = try box.dir("dst")
        let a = try box.file("src/a.txt", contents: "AAA")

        let alias = try AliasMaker.make(for: a, in: dst)
        #expect(alias.lastPathComponent == "a.txt")
        #expect(FileManager.default.fileExists(atPath: alias.path))

        let resolved = try #require(AliasMaker.resolve(alias))
        #expect(resolved.standardizedFileURL.path == a.standardizedFileURL.path)
        // 元は動かさない
        #expect(box.read("src/a.txt") == "AAA")
    }

    @Test("ディレクトリのエイリアスも作れる")
    func aliasForDirectory() throws {
        let box = try Sandbox(); defer { box.cleanUp() }
        let dst = try box.dir("dst")
        try box.file("tree/inner.txt")
        let tree = try box.dir("tree")

        let alias = try AliasMaker.make(for: tree, in: dst)
        let resolved = try #require(AliasMaker.resolve(alias))
        #expect(resolved.standardizedFileURL.path == tree.standardizedFileURL.path)
    }

    @Test("同名があっても既存を壊さない")
    func doesNotClobber() throws {
        let box = try Sandbox(); defer { box.cleanUp() }
        let dst = try box.dir("dst")
        let a = try box.file("src/a.txt")
        try box.file("dst/a.txt", contents: "先客")

        let alias = try AliasMaker.make(for: a, in: dst)
        #expect(alias.lastPathComponent != "a.txt")
        // 先にあったものはそのまま
        #expect(box.read("dst/a.txt") == "先客")
    }

    @Test("元が無ければ断る")
    func missingSource() throws {
        let box = try Sandbox(); defer { box.cleanUp() }
        let dst = try box.dir("dst")
        let ghost = box.root.appendingPathComponent("nowhere.txt")

        #expect(throws: AliasMaker.Failure.self) {
            try AliasMaker.make(for: ghost, in: dst)
        }
    }

    @Test("エイリアスは元を動かしても追いかける")
    func aliasFollowsTheMovedOriginal() throws {
        let box = try Sandbox(); defer { box.cleanUp() }
        let dst = try box.dir("dst")
        let moved = try box.dir("moved")
        let a = try box.file("src/a.txt", contents: "AAA")

        let alias = try AliasMaker.make(for: a, in: dst)
        // シンボリックリンクならここで切れる。エイリアスは追いかける
        let newPlace = moved.appendingPathComponent("a.txt")
        try FileManager.default.moveItem(at: a, to: newPlace)

        let resolved = try #require(AliasMaker.resolve(alias))
        #expect(resolved.standardizedFileURL.path == newPlace.standardizedFileURL.path)
    }
}
